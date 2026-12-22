import 'dart:io';

/// The first [bytes] bytes of [file], or all of it if it is shorter: what
/// is looked at to tell what kind of file it is.
Future<List<int>> fileHead(File file, int bytes) async {
  final opened = await file.open();
  try {
    return await opened.read(bytes);
  } finally {
    await opened.close();
  }
}
