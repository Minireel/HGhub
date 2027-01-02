import 'package:flutter/material.dart';

import '../../playback/local_playback.dart';

class SubtitleSelector extends StatefulWidget {
  const SubtitleSelector(this.playback, {super.key});
  final LocalPlayback playback;
  @override
  State<SubtitleSelector> createState() => _SubtitleSelectorState();
}

class _SubtitleSelectorState extends State<SubtitleSelector> {
  bool busy = false;
  String? error;
  Future<void> select(int? i) async {
    if (i == null || busy) return;
    setState(() {
      busy = true;
      error = null;
    });
    try {
      await widget.playback.chooseSubtitle(i);
    } catch (e) {
      error = '字幕切换失败 · $e';
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final playback = widget.playback;
    final tracks = playback.subtitles;
    if (tracks.isEmpty) return const SizedBox.shrink();
    final selected = playback.selectedSubtitle;
    final value = selected >= 0 && selected < tracks.length ? selected : -1;
    return Column(
      children: [
        DropdownButton<int>(
          isExpanded: true,
          borderRadius: BorderRadius.circular(16),
          value: value,
          items: [
            const DropdownMenuItem(value: -1, child: Text('字幕 · 关闭')),
            for (final (i, track) in tracks.indexed)
              DropdownMenuItem(
                value: i,
                child: Text(
                  "字幕 · ${track['label'] ?? track['language'] ?? '轨道 ${i + 1}'}",
                  overflow: TextOverflow.ellipsis,
                ),
              ),
          ],
          onChanged: busy ? null : select,
        ),
        if (error != null)
          Text(
            error!,
            style: TextStyle(color: Theme.of(context).colorScheme.error),
          ),
      ],
    );
  }
}
