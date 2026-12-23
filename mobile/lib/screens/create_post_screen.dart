import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';

import '../core/api.dart';
import '../core/lang.dart';
import '../core/theme.dart';
import '../motion/effects.dart';
import '../motion/motion.dart';
import '../widgets/common.dart';

/// New post: pick up to 10 photos/videos, write a caption, share.
class CreatePostScreen extends StatefulWidget {
  const CreatePostScreen({super.key});
  @override
  State<CreatePostScreen> createState() => _CreatePostScreenState();
}

class _CreatePostScreenState extends State<CreatePostScreen> {
  final List<XFile> _files = [];
  final _caption = TextEditingController();
  bool _posting = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _pick());
  }

  Future<void> _pick() async {
    final picked = await ImagePicker().pickMultiImage(maxWidth: 2400, imageQuality: 90, limit: 10);
    if (picked.isEmpty) return;
    setState(() => _files.addAll(picked.take(10 - _files.length)));
  }

  Future<void> _pickVideo() async {
    final v = await ImagePicker().pickVideo(source: ImageSource.gallery, maxDuration: const Duration(minutes: 2));
    if (v != null && _files.length < 10) setState(() => _files.add(v));
  }

  Future<void> _post() async {
    if (_files.isEmpty) {
      toast(context, 'Add at least one photo');
      return;
    }
    setState(() => _posting = true);
    try {
      await Api.upload('/posts', _files, fields: {'caption': _caption.text.trim()});
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      if (mounted) toast(context, e);
    } finally {
      if (mounted) setState(() => _posting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: C.bg,
      body: SafeArea(
        child: Column(children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 10, 16, 6),
            child: Row(children: [
              RoundButton(Icons.close_rounded, tooltip: 'Cancel', onTap: () => Navigator.pop(context)),
              const SizedBox(width: 12),
              Expanded(child: Text(tr('New post'), style: TextStyle(fontFamily: 'Display', fontSize: 22, fontWeight: FontWeight.w800))),
              SizedBox(width: 110, child: PillButton('Share', busy: _posting, onTap: _files.isEmpty ? null : _post)),
            ]),
          ),
          Expanded(
            child: ListView(padding: const EdgeInsets.all(16), children: [
              SizedBox(
                height: 200,
                child: ListView.separated(
                  scrollDirection: Axis.horizontal,
                  itemCount: _files.length + 1,
                  separatorBuilder: (_, __) => const SizedBox(width: 10),
                  itemBuilder: (_, i) {
                    if (i == _files.length) {
                      return Pressable(
                        onTap: _pick,
                        onLongPress: _pickVideo,
                        child: Container(
                          width: 150,
                          decoration: BoxDecoration(color: C.cloud, borderRadius: BorderRadius.circular(18), border: Border.all(color: C.sky, width: 2)),
                          child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                            Icon(Icons.add_photo_alternate_rounded, color: C.blue, size: 34),
                            SizedBox(height: 6),
                            Text(tr('Add photos'), style: TextStyle(color: C.blue, fontWeight: FontWeight.w700)),
                            Text(tr('hold for video'), style: TextStyle(color: C.muted, fontSize: 11)),
                          ]),
                        ),
                      );
                    }
                    final f = _files[i];
                    final isVideo = Api.guessMime(f.name).startsWith('video');
                    return PopIn(
                      key: ValueKey(f.path),
                      delay: Motion.s.stagger(i, 40),
                      child: Stack(children: [
                        ClipRRect(
                          borderRadius: BorderRadius.circular(18),
                          child: SizedBox(
                            width: 150,
                            height: 200,
                            child: isVideo
                                ? Container(color: C.night, child: const Icon(Icons.videocam_rounded, color: Colors.white, size: 40))
                                : FutureBuilder(
                                    future: f.readAsBytes(),
                                    builder: (_, snap) => snap.hasData
                                        ? Image.memory(snap.data!, fit: BoxFit.cover)
                                        : const Shimmer(height: 200, radius: 0),
                                  ),
                          ),
                        ),
                        Positioned(
                          right: 6,
                          top: 6,
                          child: RoundButton(Icons.close_rounded, tooltip: 'Remove', size: 32, onTap: () => setState(() => _files.removeAt(i))),
                        ),
                      ]),
                    );
                  },
                ),
              ),
              const SizedBox(height: 18),
              TextField(
                controller: _caption,
                maxLines: 5,
                minLines: 3,
                maxLength: 2200,
                decoration: InputDecoration(hintText: tr('Write a caption… (tag friends with @username)')),
              ),
            ]),
          ),
        ]),
      ),
    );
  }
}
