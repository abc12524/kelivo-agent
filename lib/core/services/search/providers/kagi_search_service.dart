import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:html/parser.dart' as html;
import 'package:http/http.dart' as http;

import '../../../../l10n/app_localizations.dart';
import '../search_service.dart';

class KagiSearchService extends SearchService<KagiOptions> {
  static const String endpoint = 'https://kagi.com/api/v1/search';

  @override
  String get name => 'Kagi';

  @override
  Widget description(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    return Text(
      l10n.searchProviderKagiDescription,
      style: const TextStyle(fontSize: 12),
    );
  }

  @override
  Future<SearchResult> search({
    required String query,
    required SearchCommonOptions commonOptions,
    required KagiOptions serviceOptions,
  }) async {
    try {
      final response = await http
          .post(
            Uri.parse(endpoint),
            headers: {
              'Authorization': 'Bearer ${serviceOptions.apiKey}',
              'Content-Type': 'application/json',
              'Accept': 'application/json',
            },
            body: jsonEncode({
              'query': query,
              'workflow': 'search',
              'format': 'json',
              'limit': commonOptions.resultSize.clamp(1, 1024),
            }),
          )
          .timeout(Duration(milliseconds: commonOptions.timeout));

      final payload = _decodePayload(response.body);
      if (response.statusCode != 200) {
        throw Exception(
          'API request failed: ${response.statusCode} '
          '${_errorMessage(response.body, payload: payload)}',
        );
      }
      if (payload == null) {
        throw const FormatException('Expected a JSON object response');
      }
      final errors = payload['error'];
      if (errors is List && errors.isNotEmpty) {
        throw Exception(
          'API request failed: '
          '${_errorMessage(response.body, payload: payload)}',
        );
      }

      final data = (payload['data'] as Map?)?.cast<String, dynamic>();
      final results = data?['search'] as List? ?? const <dynamic>[];
      final items = <SearchResultItem>[];
      for (final item in results) {
        if (item is! Map) continue;
        final result = item.cast<String, dynamic>();
        final title = _decodeHtmlEntities(
          (result['title'] ?? '').toString(),
        ).trim();
        final url = (result['url'] ?? '').toString().trim();
        if (title.isEmpty || url.isEmpty) continue;
        items.add(
          SearchResultItem(
            title: title,
            url: url,
            text: _decodeHtmlEntities((result['snippet'] ?? '').toString()),
          ),
        );
      }

      return SearchResult(items: items);
    } catch (error) {
      throw Exception('Kagi search failed: $error');
    }
  }

  static String _decodeHtmlEntities(String text) {
    return html.parseFragment(text.replaceAll('<', '&lt;')).text ?? '';
  }

  static Map<String, dynamic>? _decodePayload(String body) {
    try {
      final decoded = jsonDecode(body);
      if (decoded is Map) return decoded.cast<String, dynamic>();
    } catch (_) {
      // 非 JSON 响应由调用方统一报错。
    }
    return null;
  }

  static String _errorMessage(String body, {Map<String, dynamic>? payload}) {
    final errors = (payload ?? _decodePayload(body))?['error'];
    if (errors is List) {
      final messages = errors
          .whereType<Map>()
          .map((error) {
            final message = error['message']?.toString().trim() ?? '';
            if (message.isNotEmpty) return message;
            return error['code']?.toString().trim() ?? '';
          })
          .where((message) => message.isNotEmpty)
          .toList();
      if (messages.isNotEmpty) return messages.join('; ');
    }
    return body.trim().isEmpty ? 'Unknown Kagi API error' : body;
  }
}
