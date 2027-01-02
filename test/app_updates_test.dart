import 'package:flutter_test/flutter_test.dart';
import 'package:hghub/app_updates.dart';
import 'package:pub_semver/pub_semver.dart';

void main() {
  final preview = Version.parse('0.1.0-preview');
  final stable = Version.parse('0.1.0');
  final next = {'tag_name': 'v0.1.0-preview.2', 'prerelease': true};

  test('preview follows numbered previews and graduates to stable', () {
    final second = releaseVersion(next, preview)!;
    expect(second > preview, isTrue);
    expect(releaseVersion({'tag_name': 'v0.1.0'}, preview)! > second, isTrue);
    expect(releaseVersion({'tag_name': 'v0.1.0-preview'}, preview), preview);
    expect(releaseVersion({'tag_name': 'v0.0.13'}, preview)! < preview, isTrue);
    expect(
      releaseUrl(second).toString(),
      'https://github.com/Minireel/HGhub/releases/tag/v0.1.0-preview.2',
    );
  });

  test('stable ignores preview tags, prereleases and drafts', () {
    expect(releaseVersion(next, stable), isNull);
    expect(releaseVersion({'tag_name': 'v0.2.0-preview'}, stable), isNull);
    expect(releaseVersion({...next, 'tag_name': 'v0.2.0'}, stable), isNull);
    expect(
      releaseVersion({'tag_name': 'v0.2.0', 'draft': true}, preview),
      isNull,
    );
    expect(releaseVersion({'tag_name': 'flutter-1.0.0'}, preview), isNull);
    expect(releaseVersion({'tag_name': 'v0.1.1'}, stable)! > stable, isTrue);
  });
}
