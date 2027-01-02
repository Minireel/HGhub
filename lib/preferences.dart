import 'dart:convert';
import 'dart:io';

import 'package:flutter/widgets.dart';

final preferences = Preferences();

class Preferences extends ChangeNotifier {
  File? _file;
  String? get directory => _file?.parent.path;
  File? get sourcesFile =>
      _file == null ? null : File('${_file!.parent.path}/sources.json');
  Map<String, dynamic> _data = {};
  void open(String directory) {
    final file = File('$directory/preferences.json');
    file.parent.createSync(recursive: true);
    _file = file;
    if (file.existsSync()) _data = jsonDecode(file.readAsStringSync());
    muted = muteOnStartup;
  }

  String get homeMode => _data['home']?['mode'] ?? '全选';
  List<String> get homeIds =>
      (_data['home']?['ids'] as List?)?.cast<String>() ?? [];
  List<String>? get searchIds => (_data['searchIds'] as List?)?.cast<String>();
  List<String> get mobileOrder =>
      (_data['mobileOrder'] as List?)?.cast<String>() ?? const [];
  List<String> get searchHistory =>
      (_data['searchHistory'] as List?)?.cast<String>() ?? const [];

  void rememberSearch(String query) {
    final recent = searchHistory;
    if (recent.firstOrNull == query) return;
    set('searchHistory', [query, ...recent.where((q) => q != query).take(19)]);
  }

  bool muted = false;
  String? get theme => _data['theme'];
  int get seed => _data['seed'] ?? 0;
  String get colorStyle => _data['colorStyle'] ?? 'tonalSpot';
  bool get pureBlack => _data['pureBlack'] ?? false;
  int get start => _data['start'] ?? 0;
  int get columns => _data['columns'] ?? 0;
  bool get complete => _data['complete'] ?? false;
  bool get tabIcons => _data['icons'] ?? true;
  bool get autoplay => _data['autoplay'] ?? true;
  bool get autoNext => _data['autoNext'] ?? false;
  bool get preload => _data['preload'] ?? true;
  bool get fallback => _data['fallback'] ?? false;
  bool get muteOnStartup => _data['mute'] ?? false;
  void set(String key, Object value) {
    final next = {..._data, key: value};
    if (_file case final file?) {
      final temp = File('${file.path}.tmp');
      temp.writeAsStringSync(jsonEncode(next));
      temp.renameSync(file.path);
    }
    _data = next;
    notifyListeners();
  }
}
