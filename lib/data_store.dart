import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart' show rootBundle;
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';

import 'engine/section.dart';

class SectionData {
  final List<Section> sections;
  final String generated;
  final String origin; // "wbudowana" / "pobrana"
  const SectionData(this.sections, this.generated, this.origin);
}

/// Lista odcinków: wbudowana w aplikację + opcjonalnie pobrana nowsza wersja.
class DataStore {
  /// Adres pliku z listą odcinków (wstawiany przy budowaniu aplikacji).
  static const dataUrl = String.fromEnvironment('DATA_URL');

  Future<File> _cacheFile() async {
    final dir = await getApplicationSupportDirectory();
    return File('${dir.path}/sections.json');
  }

  Future<SectionData> load() async {
    Map<String, dynamic> json =
        jsonDecode(await rootBundle.loadString('assets/sections.json'))
            as Map<String, dynamic>;
    var origin = 'wbudowana';
    try {
      final f = await _cacheFile();
      if (await f.exists()) {
        final cached =
            jsonDecode(await f.readAsString()) as Map<String, dynamic>;
        final a = (cached['generated'] ?? '').toString();
        final b = (json['generated'] ?? '').toString();
        if (a.compareTo(b) > 0 && parseSections(cached).isNotEmpty) {
          json = cached;
          origin = 'pobrana';
        }
      }
    } catch (_) {
      // uszkodzony plik pobrany - zostajemy przy wbudowanej liście
    }
    return SectionData(
        parseSections(json), (json['generated'] ?? '?').toString(), origin);
  }

  Future<SectionData> update() async {
    if (dataUrl.isEmpty) {
      throw Exception('Ta wersja nie ma adresu aktualizacji.');
    }
    final r = await http
        .get(Uri.parse(dataUrl))
        .timeout(const Duration(seconds: 20));
    if (r.statusCode != 200) {
      throw Exception('Serwer zwrócił błąd ${r.statusCode}.');
    }
    final body = utf8.decode(r.bodyBytes);
    final json = jsonDecode(body) as Map<String, dynamic>;
    final list = parseSections(json);
    if (list.isEmpty) throw Exception('Pobrana lista jest pusta.');
    await (await _cacheFile()).writeAsString(body);
    return SectionData(list, (json['generated'] ?? '?').toString(), 'pobrana');
  }
}
