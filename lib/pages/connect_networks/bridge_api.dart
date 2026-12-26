// SPDX-FileCopyrightText: 2019-Present Contributors to FluffyChat
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'dart:async';
import 'dart:convert';

import 'package:matrix/matrix.dart';

/// LJ fork: a mautrix bridge's provisioning API, reached through the server
/// add-on's /_lj/bridge/{name}/ relay (see server-addon/bridges.go).
class BridgeApi {
  final Client client;
  final String name;
  BridgeApi(this.client, this.name);

  static Future<List<String>> list(Client client) async {
    final json = await _send(client, 'GET', '/_lj/bridges');
    return (json['bridges'] as List).cast<String>();
  }

  Future<Map<String, dynamic>> get(String path) =>
      _send(client, 'GET', '/_lj/bridge/$name/v3/$path');

  Future<Map<String, dynamic>> post(
    String path, [
    Map<String, Object?>? body,
    Duration timeout = const Duration(seconds: 45),
  ]) => _send(client, 'POST', '/_lj/bridge/$name/v3/$path', body, timeout);

  /// Any other add-on call (e.g. the sign-in browser, /_lj/signin/*).
  static Future<Map<String, dynamic>> addon(
    Client client,
    String method,
    String path, [
    Object? body,
  ]) => _send(client, method, path, body);

  static Future<Map<String, dynamic>> _send(
    Client client,
    String method,
    String path, [
    Object? body,
    Duration timeout = const Duration(seconds: 45),
  ]) async {
    final uri = client.homeserver!.resolve(path);
    final headers = {
      'Authorization': 'Bearer ${client.accessToken}',
      'Content-Type': 'application/json',
    };
    final resp =
        await (method == 'GET'
                ? client.httpClient.get(uri, headers: headers)
                : client.httpClient.post(
                    uri,
                    headers: headers,
                    body: jsonEncode(body ?? const {}),
                  ))
            .timeout(timeout);
    Object? json;
    try {
      json = jsonDecode(utf8.decode(resp.bodyBytes));
    } catch (_) {}
    // create_dm answers 201 when it made the chat.
    if (resp.statusCode ~/ 100 != 2 || json is! Map<String, dynamic>) {
      throw BridgeException(
        json is Map ? '${json['error'] ?? json['errcode']}' : 'Server error',
        resp.statusCode,
      );
    }
    return json;
  }
}

class BridgeException implements Exception {
  final String message;
  final int status;
  BridgeException(this.message, this.status);

  /// A proxy gave up on a long wait (QR/emoji steps): ask again.
  bool get isGatewayTimeout => const {502, 504, 524}.contains(status);

  @override
  String toString() => message;
}
