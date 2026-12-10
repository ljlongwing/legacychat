import 'dart:typed_data';

import 'package:cross_file/cross_file.dart';
import 'package:fluffychat/utils/matrix_sdk_extensions/matrix_file_extension.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:matrix/matrix.dart';

void main() {
  // A pasted Windows screenshot: 32-bit BMP, smaller than the 1600 px limit.
  final bmp = Uint8List.fromList(
    img.encodeBmp(img.Image(width: 491, height: 540, numChannels: 4)),
  );

  test('XFile.fromData takes its name from path on desktop', () {
    final x = XFile.fromData(
      bmp,
      path: 'screenshot-1.png',
      mimeType: 'image/png',
    );
    expect(x.name, 'screenshot-1.png');
  });

  test('detectFileType keeps the given mimetype', () {
    final f = MatrixFile(
      bytes: bmp,
      name: '',
      mimeType: 'image/png',
    ).detectFileType;
    expect(f, isA<MatrixImageFile>());
    expect(f.mimeType, 'image/png');
  });

  test(
    'shrinking a pasted screenshot gives a PNG and never enlarges it',
    () async {
      final shrunk = await MatrixImageFile.shrink(
        bytes: bmp,
        name: 'screenshot-1.png',
        mimeType: 'image/png',
        maxDimension: 1600,
        nativeImplementations: NativeImplementationsDummy(),
      );
      expect(shrunk.mimeType, 'image/png');
      expect([shrunk.width, shrunk.height], [491, 540]);
      expect(shrunk.bytes.sublist(1, 4), 'PNG'.codeUnits);
    },
  );
}
