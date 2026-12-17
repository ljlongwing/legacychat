package main

import (
	"context"
	"crypto/rand"
	"encoding/hex"
	"encoding/json"
	"errors"
	"fmt"
	"io"
	"maps"
	"net"
	"net/http"
	"net/http/httputil"
	"net/url"
	"os"
	"regexp"
	"strings"
	"sync"
	"sync/atomic"
	"time"

	"golang.org/x/net/websocket"
	"maunium.net/go/mautrix/id"
)

// Sign-in browser: networks that only sign in on their own web page (LinkedIn,
// Slack, Google's security check) need that page's cookies, which a web app
// can never read. Instead the page runs in a Chromium on this server and the
// person drives it through a streamed view (Selkies) inside LegacyChat; the
// add-on reads the cookies over the DevTools protocol, like the Android and
// Windows apps do in their own WebView.
//
//	POST /_lj/signin/start            cookies-step params → {session, viewer}
//	GET  /_lj/signin/{sid}/result     {status: pending|done|gone, values}
//	POST /_lj/signin/{sid}/cancel
//	ANY  /_lj/signin/{sid}/view/...   the streamed browser (sid is the secret)
//
// Each sign-in gets a fresh browser context (own cookies, nothing shared) that
// is thrown away when it finishes, is cancelled or after 15 minutes.
//
//	SIGNIN_VIEW  Selkies web client, e.g. http://signin-browser:3000
//	             (container started with SUBFOLDER=/_lj/signin/view/)
//	SIGNIN_CDP   Chromium's DevTools port, e.g. signin-browser:9223
//
// shortcut: one sign-in at a time (a new one ends the previous one); fine
// for a family server, a pool of browsers if that ever pinches.

const signinMaxAge = 15 * time.Minute

type signinParams struct {
	URL            string         `json:"url"`
	UserAgent      string         `json:"user_agent"`
	WaitForURL     string         `json:"wait_for_url_pattern"`
	ExtractJS      string         `json:"extract_js"`
	InitialCookies []signinCookie `json:"initial_cookies"`
	Fields         []struct {
		ID       string `json:"id"`
		Required bool   `json:"required"`
		Pattern  string `json:"pattern"`
		Sources  []struct {
			Type         string `json:"type"`
			Name         string `json:"name"`
			CookieDomain string `json:"cookie_domain"`
		} `json:"sources"`
	} `json:"fields"`
}

type signinCookie struct {
	Name     string `json:"name"`
	Value    string `json:"value"`
	Domain   string `json:"domain"`
	Path     string `json:"path,omitempty"`
	Secure   bool   `json:"secure,omitempty"`
	HTTPOnly bool   `json:"http_only,omitempty"`
}

type signinSession struct {
	id      string
	user    id.UserID
	params  signinParams
	cdp     *cdpConn
	context string // browser context id
	target  string
	cancel  context.CancelFunc

	mu      sync.Mutex
	special map[string]string
	values  map[string]string
	done    bool
	lastURL string
}

type signinManager struct {
	view *url.URL
	cdp  string

	mu  sync.Mutex
	cur *signinSession
}

func (a *app) signinRoutes(mux *http.ServeMux, c *authCache) bool {
	view, err := url.Parse(os.Getenv("SIGNIN_VIEW"))
	cdp := os.Getenv("SIGNIN_CDP")
	if err != nil || view.Host == "" || cdp == "" {
		return false
	}
	m := &signinManager{view: view, cdp: cdp}
	mux.HandleFunc("POST /_lj/signin/start", func(w http.ResponseWriter, r *http.Request) {
		user, ok := a.userOf(r, c)
		if !ok {
			jsonErr(w, http.StatusUnauthorized, "unauthorized")
			return
		}
		var p signinParams
		if err := json.NewDecoder(io.LimitReader(r.Body, 1<<20)).Decode(&p); err != nil || !strings.HasPrefix(p.URL, "https://") {
			jsonErr(w, http.StatusBadRequest, "bad params")
			return
		}
		s, err := m.start(user, p)
		if err != nil {
			log.Err(err).Msg("sign-in browser start")
			jsonErr(w, http.StatusBadGateway, "sign-in browser unavailable")
			return
		}
		jsonOut(w, map[string]any{"session": s.id, "viewer": "/_lj/signin/" + s.id + "/view/"})
	})
	mux.HandleFunc("GET /_lj/signin/{sid}/result", func(w http.ResponseWriter, r *http.Request) {
		user, ok := a.userOf(r, c)
		if !ok {
			jsonErr(w, http.StatusUnauthorized, "unauthorized")
			return
		}
		s := m.get(r.PathValue("sid"))
		if s == nil || s.user != user {
			jsonOut(w, map[string]any{"status": "gone"})
			return
		}
		s.mu.Lock()
		done, values := s.done, s.values
		s.mu.Unlock()
		if !done {
			jsonOut(w, map[string]any{"status": "pending"})
			return
		}
		m.end(s)
		jsonOut(w, map[string]any{"status": "done", "values": values})
	})
	mux.HandleFunc("POST /_lj/signin/{sid}/cancel", func(w http.ResponseWriter, r *http.Request) {
		user, ok := a.userOf(r, c)
		if !ok {
			jsonErr(w, http.StatusUnauthorized, "unauthorized")
			return
		}
		if s := m.get(r.PathValue("sid")); s != nil && s.user == user {
			m.end(s)
		}
		jsonOut(w, map[string]any{})
	})
	// The viewer can't send a Matrix token (an iframe), so the unguessable
	// session id in the path is its key, valid only while the sign-in runs.
	mux.HandleFunc("/_lj/signin/{sid}/view/{path...}", func(w http.ResponseWriter, r *http.Request) {
		if m.get(r.PathValue("sid")) == nil {
			http.NotFound(w, r)
			return
		}
		proxy := &httputil.ReverseProxy{Rewrite: func(pr *httputil.ProxyRequest) {
			u := *m.view
			u.Path = "/_lj/signin/view/" + r.PathValue("path")
			u.RawQuery = r.URL.RawQuery
			pr.Out.URL = &u
			pr.Out.Host = m.view.Host
		}, ModifyResponse: func(resp *http.Response) error {
			resp.Header.Del("X-Frame-Options") // shown inside LegacyChat
			return nil
		}}
		proxy.ServeHTTP(w, r)
	})
	return true
}

func (m *signinManager) get(sid string) *signinSession {
	m.mu.Lock()
	defer m.mu.Unlock()
	if m.cur != nil && m.cur.id == sid {
		return m.cur
	}
	return nil
}

func (m *signinManager) start(user id.UserID, p signinParams) (*signinSession, error) {
	m.mu.Lock()
	prev := m.cur
	m.cur = nil
	m.mu.Unlock()
	if prev != nil {
		m.end(prev)
	}
	cdp, err := dialCDP(m.cdp)
	if err != nil {
		return nil, err
	}
	b := make([]byte, 16)
	_, _ = rand.Read(b)
	ctx, cancel := context.WithTimeout(context.Background(), signinMaxAge)
	s := &signinSession{id: hex.EncodeToString(b), user: user, params: p, cdp: cdp, cancel: cancel, special: map[string]string{}}
	fail := func(err error) (*signinSession, error) {
		cancel()
		cdp.close()
		return nil, err
	}
	var bc struct{ BrowserContextID string }
	if err := cdp.call("", "Target.createBrowserContext", map[string]any{"disposeOnDetach": true}, &bc); err != nil {
		return fail(err)
	}
	s.context = bc.BrowserContextID
	if len(p.InitialCookies) > 0 {
		cookies := make([]map[string]any, 0, len(p.InitialCookies))
		for _, c := range p.InitialCookies {
			cookies = append(cookies, map[string]any{
				"name": c.Name, "value": c.Value, "domain": c.Domain, "path": cmpOr(c.Path, "/"),
				"secure": c.Secure, "httpOnly": c.HTTPOnly,
			})
		}
		if err := cdp.call("", "Storage.setCookies", map[string]any{"cookies": cookies, "browserContextId": s.context}, nil); err != nil {
			return fail(err)
		}
	}
	var t struct{ TargetID string }
	if err := cdp.call("", "Target.createTarget", map[string]any{"url": "about:blank", "browserContextId": s.context, "newWindow": true}, &t); err != nil {
		return fail(err)
	}
	s.target = t.TargetID
	// Pages left over from an earlier sign-in. Only after ours exists:
	// Chromium quits when its last window closes.
	var targets struct {
		TargetInfos []struct {
			TargetID         string `json:"targetId"`
			Type             string `json:"type"`
			BrowserContextID string `json:"browserContextId"`
		} `json:"targetInfos"`
	}
	if err := cdp.call("", "Target.getTargets", nil, &targets); err == nil {
		for _, t := range targets.TargetInfos {
			if t.Type == "page" && t.TargetID != s.target {
				_ = cdp.call("", "Target.closeTarget", map[string]any{"targetId": t.TargetID}, nil)
			}
		}
	}
	var att struct{ SessionID string }
	if err := cdp.call("", "Target.attachToTarget", map[string]any{"targetId": s.target, "flatten": true}, &att); err != nil {
		return fail(err)
	}
	sess := att.SessionID
	var win struct{ WindowID int }
	if cdp.call("", "Browser.getWindowForTarget", map[string]any{"targetId": s.target}, &win) == nil {
		_ = cdp.call("", "Browser.setWindowBounds", map[string]any{"windowId": win.WindowID, "bounds": map[string]any{"windowState": "maximized"}}, nil)
	}
	if p.UserAgent != "" {
		_ = cdp.call(sess, "Emulation.setUserAgentOverride", map[string]any{"userAgent": p.UserAgent}, nil)
	}
	if err := cdp.call(sess, "Page.navigate", map[string]any{"url": p.URL}, nil); err != nil {
		return fail(err)
	}
	m.mu.Lock()
	m.cur = s
	m.mu.Unlock()
	go m.watch(ctx, s, sess)
	log.Info().Str("user", string(user)).Str("url", p.URL).Msg("sign-in browser started")
	return s, nil
}

// end closes the session's pages and forgets their cookies.
func (m *signinManager) end(s *signinSession) {
	m.mu.Lock()
	if m.cur == s {
		m.cur = nil
	}
	m.mu.Unlock()
	s.cancel()
	// A blank window first, so closing the sign-in's doesn't quit Chromium.
	_ = s.cdp.call("", "Target.createTarget", map[string]any{"url": "about:blank", "newWindow": true}, nil)
	_ = s.cdp.call("", "Target.disposeBrowserContext", map[string]any{"browserContextId": s.context}, nil)
	s.cdp.close()
}

// watch: every 2 s, the same checks as the apps' CookieLoginPage — run the
// bridge's extract_js once per page, then collect the fields.
func (m *signinManager) watch(ctx context.Context, s *signinSession, sess string) {
	defer func() {
		if ctx.Err() == context.DeadlineExceeded {
			m.end(s)
		}
	}()
	tick := time.NewTicker(2 * time.Second)
	defer tick.Stop()
	for {
		select {
		case <-ctx.Done():
			return
		case <-tick.C:
		}
		var info struct {
			TargetInfo struct{ URL string } `json:"targetInfo"`
		}
		if s.cdp.call("", "Target.getTargetInfo", map[string]any{"targetId": s.target}, &info) != nil {
			continue
		}
		u := info.TargetInfo.URL
		if s.params.ExtractJS != "" && u != s.lastURL {
			s.lastURL = u
			go s.runExtract(sess)
		}
		if s.params.WaitForURL != "" {
			if re, err := regexp.Compile(s.params.WaitForURL); err != nil || !re.MatchString(u) {
				continue
			}
		}
		if values := s.collect(sess); values != nil {
			s.mu.Lock()
			s.values, s.done = values, true
			s.mu.Unlock()
			return
		}
	}
}

func (s *signinSession) runExtract(sess string) {
	var res struct {
		Result struct{ Value map[string]any } `json:"result"`
	}
	err := s.cdp.call(sess, "Runtime.evaluate", map[string]any{
		"expression": "(async () => await (" + s.params.ExtractJS + "))()", "awaitPromise": true, "returnByValue": true,
	}, &res)
	if err != nil {
		return
	}
	s.mu.Lock()
	for k, v := range res.Result.Value {
		if v != nil {
			s.special[k] = fmt.Sprint(v)
		}
	}
	s.mu.Unlock()
}

type signinCookieVal struct{ Name, Value, Domain string }

func (s *signinSession) collect(sess string) map[string]string {
	var cs struct {
		Cookies []signinCookieVal `json:"cookies"`
	}
	_ = s.cdp.call("", "Storage.getCookies", map[string]any{"browserContextId": s.context}, &cs)
	s.mu.Lock()
	special := maps.Clone(s.special)
	s.mu.Unlock()
	return s.params.pick(cs.Cookies, special, func(key string) string {
		var res struct {
			Result struct{ Value any } `json:"result"`
		}
		if s.cdp.call(sess, "Runtime.evaluate", map[string]any{
			"expression": "localStorage.getItem(" + jsonString(key) + ")", "returnByValue": true,
		}, &res) == nil && res.Result.Value != nil {
			return fmt.Sprint(res.Result.Value)
		}
		return ""
	})
}

// pick: each field's first source with a (pattern-matching) value; nil until
// every required field has one.
func (p *signinParams) pick(cookies []signinCookieVal, special map[string]string, localStorage func(string) string) map[string]string {
	out := map[string]string{}
	for _, f := range p.Fields {
		for _, src := range f.Sources {
			var v string
			switch src.Type {
			case "cookie":
				want := strings.TrimPrefix(src.CookieDomain, ".")
				for _, c := range cookies {
					if c.Name == src.Name && (want == "" || strings.TrimPrefix(c.Domain, ".") == want) {
						v = c.Value
						break
					}
				}
			case "special":
				v = special[f.ID]
			case "local_storage":
				v = localStorage(src.Name)
			}
			if v == "" || v == "null" {
				continue
			}
			if f.Pattern != "" {
				if re, err := regexp.Compile(f.Pattern); err != nil || !re.MatchString(v) {
					continue
				}
			}
			out[f.ID] = v
			break
		}
		if _, ok := out[f.ID]; f.Required && !ok {
			return nil
		}
	}
	return out
}

func cmpOr(a, b string) string {
	if a != "" {
		return a
	}
	return b
}

func jsonString(s string) string {
	b, _ := json.Marshal(s)
	return string(b)
}

// cdpConn: a minimal DevTools protocol client over the browser's websocket.
type cdpConn struct {
	ws      *websocket.Conn
	next    atomic.Int64
	mu      sync.Mutex
	pending map[int64]chan cdpReply
}

type cdpReply struct {
	Result json.RawMessage
	Error  *struct{ Message string }
}

func dialCDP(addr string) (*cdpConn, error) {
	// Chromium only answers DevTools requests addressed to localhost or an IP,
	// so connect to the container but say "localhost".
	get := func(path string) (*http.Response, error) {
		req, _ := http.NewRequest("GET", "http://"+addr+path, nil)
		req.Host = "localhost"
		return (&http.Client{Timeout: 5 * time.Second}).Do(req)
	}
	resp, err := get("/json/version")
	if err != nil {
		return nil, err
	}
	defer resp.Body.Close()
	var v struct {
		WS string `json:"webSocketDebuggerUrl"`
	}
	if err := json.NewDecoder(resp.Body).Decode(&v); err != nil || v.WS == "" {
		return nil, fmt.Errorf("no DevTools websocket: %v", err)
	}
	loc, err := url.Parse(v.WS)
	if err != nil {
		return nil, err
	}
	loc.Host = "localhost"
	cfg, err := websocket.NewConfig(loc.String(), "http://localhost")
	if err != nil {
		return nil, err
	}
	raw, err := net.DialTimeout("tcp", addr, 5*time.Second)
	if err != nil {
		return nil, err
	}
	ws, err := websocket.NewClient(cfg, raw)
	if err != nil {
		raw.Close()
		return nil, err
	}
	ws.MaxPayloadBytes = 64 << 20
	c := &cdpConn{ws: ws, pending: map[int64]chan cdpReply{}}
	go c.read()
	return c, nil
}

func (c *cdpConn) read() {
	for {
		var msg struct {
			ID int64 `json:"id"`
			cdpReply
		}
		if err := websocket.JSON.Receive(c.ws, &msg); err != nil {
			c.mu.Lock()
			for id, ch := range c.pending {
				close(ch)
				delete(c.pending, id)
			}
			c.pending = nil
			c.mu.Unlock()
			return
		}
		if msg.ID == 0 {
			continue // an event
		}
		c.mu.Lock()
		ch := c.pending[msg.ID]
		delete(c.pending, msg.ID)
		c.mu.Unlock()
		if ch != nil {
			ch <- msg.cdpReply
		}
	}
}

func (c *cdpConn) call(session, method string, params any, out any) error {
	id := c.next.Add(1)
	ch := make(chan cdpReply, 1)
	c.mu.Lock()
	if c.pending == nil {
		c.mu.Unlock()
		return errors.New("DevTools connection closed")
	}
	c.pending[id] = ch
	c.mu.Unlock()
	msg := map[string]any{"id": id, "method": method}
	if params != nil {
		msg["params"] = params
	}
	if session != "" {
		msg["sessionId"] = session
	}
	if err := websocket.JSON.Send(c.ws, msg); err != nil {
		return err
	}
	select {
	case r, ok := <-ch:
		if !ok {
			return errors.New("DevTools connection closed")
		}
		if r.Error != nil {
			return fmt.Errorf("%s: %s", method, r.Error.Message)
		}
		if out != nil {
			return json.Unmarshal(r.Result, out)
		}
		return nil
	case <-time.After(30 * time.Second):
		return fmt.Errorf("%s: timed out", method)
	}
}

func (c *cdpConn) close() { c.ws.Close() }
