#include "spell_check.h"

#include <spellcheck.h>
#include <windows.h>
#include <wrl/client.h>

#include <string>

using flutter::EncodableList;
using flutter::EncodableMap;
using flutter::EncodableValue;
using Microsoft::WRL::ComPtr;

namespace {

std::wstring Utf8ToWide(const std::string& s) {
  if (s.empty()) return {};
  int n = MultiByteToWideChar(CP_UTF8, 0, s.data(), (int)s.size(), nullptr, 0);
  std::wstring w(n, L'\0');
  MultiByteToWideChar(CP_UTF8, 0, s.data(), (int)s.size(), w.data(), n);
  return w;
}

std::string WideToUtf8(const wchar_t* w) {
  int n = WideCharToMultiByte(CP_UTF8, 0, w, -1, nullptr, 0, nullptr, nullptr);
  if (n <= 1) return {};
  std::string s(n - 1, '\0');
  WideCharToMultiByte(CP_UTF8, 0, w, -1, s.data(), n, nullptr, nullptr);
  return s;
}

// The checker for the user's Windows language (falls back to en-US).
// Created on first use, on the platform (UI) thread where COM is initialized.
ISpellChecker* Checker() {
  // Raw and never released: a static ComPtr would Release() after COM has
  // been shut down at exit.
  static ISpellChecker* checker = nullptr;
  static bool tried = false;
  if (tried) return checker;
  tried = true;
  ComPtr<ISpellCheckerFactory> factory;
  if (FAILED(CoCreateInstance(__uuidof(SpellCheckerFactory), nullptr,
                              CLSCTX_INPROC_SERVER, IID_PPV_ARGS(&factory)))) {
    return nullptr;
  }
  wchar_t locale[LOCALE_NAME_MAX_LENGTH] = L"en-US";
  GetUserDefaultLocaleName(locale, LOCALE_NAME_MAX_LENGTH);
  BOOL supported = FALSE;
  if (FAILED(factory->IsSupported(locale, &supported)) || !supported) {
    wcscpy_s(locale, L"en-US");
  }
  factory->CreateSpellChecker(locale, &checker);
  return checker;
}

EncodableList Suggestions(ISpellChecker* checker, const std::wstring& word) {
  EncodableList out;
  ComPtr<IEnumString> list;
  if (FAILED(checker->Suggest(word.c_str(), &list)) || !list) return out;
  LPOLESTR s = nullptr;
  while (out.size() < 5 && list->Next(1, &s, nullptr) == S_OK) {
    out.emplace_back(WideToUtf8(s));
    CoTaskMemFree(s);
  }
  return out;
}

EncodableList Check(const std::string& utf8) {
  EncodableList result;
  ISpellChecker* checker = Checker();
  if (!checker) return result;
  const std::wstring text = Utf8ToWide(utf8);
  ComPtr<IEnumSpellingError> errors;
  if (FAILED(checker->ComprehensiveCheck(text.c_str(), &errors)) || !errors) {
    return result;
  }
  ComPtr<ISpellingError> error;
  while (errors->Next(&error) == S_OK) {
    ULONG start = 0, length = 0;
    CORRECTIVE_ACTION action = CORRECTIVE_ACTION_NONE;
    error->get_StartIndex(&start);
    error->get_Length(&length);
    error->get_CorrectiveAction(&action);
    EncodableList suggestions;
    if (action == CORRECTIVE_ACTION_GET_SUGGESTIONS) {
      suggestions = Suggestions(checker, text.substr(start, length));
    } else if (action == CORRECTIVE_ACTION_REPLACE) {
      LPWSTR replacement = nullptr;
      if (SUCCEEDED(error->get_Replacement(&replacement)) && replacement) {
        suggestions.emplace_back(WideToUtf8(replacement));
        CoTaskMemFree(replacement);
      }
    } else {
      error.Reset();
      continue;  // e.g. a repeated word: not worth an underline
    }
    result.emplace_back(EncodableMap{
        {EncodableValue("start"), EncodableValue((int)start)},
        {EncodableValue("end"), EncodableValue((int)(start + length))},
        {EncodableValue("suggestions"), EncodableValue(suggestions)},
    });
    error.Reset();
  }
  return result;
}

}  // namespace

std::unique_ptr<flutter::MethodChannel<EncodableValue>>
RegisterSpellCheckChannel(flutter::BinaryMessenger* messenger) {
  auto channel = std::make_unique<flutter::MethodChannel<EncodableValue>>(
      messenger, "legacychat/spellcheck",
      &flutter::StandardMethodCodec::GetInstance());
  channel->SetMethodCallHandler([](const auto& call, auto result) {
    const auto* text = std::get_if<std::string>(call.arguments());
    if (!text) {
      result->Error("bad_args", "expected a string");
      return;
    }
    if (call.method_name() == "check") {
      result->Success(EncodableValue(Check(*text)));
    } else if (call.method_name() == "add") {
      ISpellChecker* checker = Checker();
      if (checker) checker->Add(Utf8ToWide(*text).c_str());
      result->Success();
    } else {
      result->NotImplemented();
    }
  });
  return channel;
}
