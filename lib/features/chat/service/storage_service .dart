import 'dart:io';
import 'package:firebase_storage/firebase_storage.dart';
import 'package:uuid/uuid.dart';

class StorageService {
  final _storage = FirebaseStorage.instance;
  final _uuid = const Uuid();

  Future<({String url, String name})> uploadChatFile({
    required File file,
    required String channelId,
    required String fileName,
  }) async {
    final ext = fileName.split('.').last;
    final id = _uuid.v4();
    final ref = _storage.ref('chat/$channelId/$id.$ext');
    await ref.putFile(file);
    final url = await ref.getDownloadURL();
    return (url: url, name: fileName);
  }

  Future<void> deleteFile(String url) async {
    try {
      await _storage.refFromURL(url).delete();
    } catch (_) {
      // file may already be gone
    }
  }
}
