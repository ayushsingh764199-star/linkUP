import 'package:flutter/material.dart';

import '../core/theme.dart';
import '../core/api.dart';
import '../core/lang.dart';
import '../widgets/common.dart';
import '../widgets/post_card.dart';

/// One post on its own (opened from a profile grid or a notification).
class PostDetailScreen extends StatefulWidget {
  final int postId;
  const PostDetailScreen({super.key, required this.postId});
  @override
  State<PostDetailScreen> createState() => _PostDetailScreenState();
}

class _PostDetailScreenState extends State<PostDetailScreen> {
  Map<String, dynamic>? _post;
  String? _error;

  @override
  void initState() {
    super.initState();
    Api.get('/posts/${widget.postId}').then((r) {
      if (mounted) setState(() => _post = Map<String, dynamic>.from(r as Map));
    }).catchError((Object e) {
      if (mounted) setState(() => _error = '$e');
    });
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: C.tint,
      appBar: AppBar(title: Text(tr('Post'), style: TextStyle(fontWeight: FontWeight.w800)), backgroundColor: C.tint),
      body: _error != null
          ? Center(child: Text(_error!))
          : _post == null
              ? const Center(child: CircularProgressIndicator())
              : ListView(padding: const EdgeInsets.only(top: 8), children: [
                  PostCard(post: _post!, onDeleted: () => Navigator.pop(context)),
                ]),
    );
  }
}

// Re-exported so other files can show a toast without importing common.dart separately.
void showPostError(BuildContext context, Object e) => toast(context, e);
