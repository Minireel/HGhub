import 'package:pub_semver/pub_semver.dart';

final _tag = RegExp(
  r'^v((?:0|[1-9]\d*)\.(?:0|[1-9]\d*)\.(?:0|[1-9]\d*)(?:-preview(?:\.[1-9]\d*)?)?)$',
);

Version? releaseVersion(Map<String, dynamic> entry, Version current) {
  if (entry['draft'] == true) return null;
  final match = _tag.firstMatch(entry['tag_name'] as String);
  if (match == null) return null;
  final version = Version.parse(match[1]!);
  if (!current.isPreRelease &&
      (entry['prerelease'] == true || version.isPreRelease)) {
    return null;
  }
  return version;
}

Uri releaseUrl(Version version) =>
    Uri.https('github.com', '/Minireel/HGhub/releases/tag/v$version');
