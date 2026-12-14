import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;

import '../../../../l10n/app_localizations.dart';
import '../search_service.dart';

class DeepSeekSearchService extends SearchService<DeepSeekOptions> {
  @override
  String get name => 'DeepSeek';

  @override
  Widget description(BuildContext context) => Text(
    AppLocalizations.of(context)!.searchProviderDeepSeekDescription,
    style: const TextStyle(fontSize: 12),
  );

  @override
  Future<SearchResult> search({
    required String query,
    required SearchCommonOptions commonOptions,
    required DeepSeekOptions serviceOptions,
  }) async {
    try {
      final response = await http
          .post(
            Uri.parse(serviceOptions.resolvedUrl),
            headers: {
              'Authorization': 'Bearer ${serviceOptions.apiKey}',
              'Content-Type': 'application/json',
              'Accept': 'application/json',
            },
            body: jsonEncode({
              'query': query,
              'count': commonOptions.resultSize.clamp(1, 50),
              'need_content': false,
            }),
          )
          .timeout(Duration(milliseconds: commonOptions.timeout));

      final body = utf8.decode(response.bodyBytes);
      if (response.statusCode != 200) {
        throw Exception('HTTP ${response.statusCode}: $body');
      }

      final data = jsonDecode(body) as Map<String, dynamic>;
      final results = data['results'] as List;
      return SearchResult(
        items: results.map((item) {
          final result = item as Map<String, dynamic>;
          final summary = (result['summary'] ?? '').toString();
          var text = summary.trim().isNotEmpty
              ? summary
              : (result['snippet'] ?? '').toString();
          final rawDate = result['date'];
          final publishedAt = rawDate is String
              ? DateTime.tryParse(rawDate)
              : null;
          if (publishedAt != null && publishedAt.isUtc) {
            final date = publishedAt.toIso8601String().split('T').first;
            text = '[Published: $date] $text';
          }
          return SearchResultItem(
            title: (result['title'] ?? '').toString(),
            url: (result['url'] ?? '').toString(),
            text: text,
          );
        }).toList(),
      );
    } catch (e) {
      throw Exception('DeepSeek search failed: $e');
    }
  }
}
