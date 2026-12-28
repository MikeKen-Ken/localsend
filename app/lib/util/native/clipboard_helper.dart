import 'dart:convert';

import 'package:common/model/file_type.dart';
import 'package:file_selector/file_selector.dart';
import 'package:flutter/services.dart';
import 'package:localsend_app/model/cross_file.dart';
import 'package:localsend_app/util/determine_image_type.dart';
import 'package:localsend_app/util/file_path_helper.dart';
import 'package:localsend_app/util/image_converter.dart';
import 'package:localsend_app/util/native/cross_file_converters.dart';
import 'package:pasteboard/pasteboard.dart';
import 'package:uri_content/uri_content.dart';
import 'package:uuid/uuid.dart';

const _uuid = Uuid();
final _uriContent = UriContent();

/// Extracts text, image, or file entries from the system clipboard as [CrossFile] items.
Future<List<CrossFile>> readClipboardAsCrossFiles() async {
  final textData = await Clipboard.getData(Clipboard.kTextPlain);
  final text = textData?.text;
  if (text != null && text.trim().isNotEmpty) {
    final bytes = utf8.encode(text);
    return [
      CrossFile(
        name: '${_uuid.v4()}.txt',
        fileType: FileType.text,
        size: bytes.length,
        thumbnail: null,
        asset: null,
        path: null,
        bytes: bytes,
        lastModified: null,
        lastAccessed: null,
      ),
    ];
  }

  final image = await Pasteboard.image;
  if (image != null) {
    Uint8List currImage = image;
    String imageType = determineImageType(image);
    if (imageType == 'bmp') {
      try {
        currImage = await convertBmpToPng(image);
        imageType = 'png';
      } catch (_) {}
    }
    final now = DateTime.now();
    String twoDigit(int n) => n.toString().padLeft(2, '0');
    final fileName =
        'clipboard_${now.year}-${twoDigit(now.month)}-${twoDigit(now.day)}_${twoDigit(now.hour)}-${twoDigit(now.minute)}.$imageType';
    return [
      CrossFile(
        name: fileName,
        fileType: FileType.image,
        size: currImage.length,
        thumbnail: currImage,
        asset: null,
        path: null,
        bytes: currImage,
        lastModified: null,
        lastAccessed: null,
      ),
    ];
  }

  final paths = await Pasteboard.files();
  if (paths.isNotEmpty) {
    final results = <CrossFile>[];
    for (final filePath in paths) {
      final xFile = XFile(filePath);
      if (!filePath.startsWith('content://')) {
        results.add(await CrossFileConverters.convertXFile(xFile));
      } else {
        results.add(
          CrossFile(
            name: xFile.name,
            fileType: xFile.name.guessFileType(),
            size: await _uriContent.getContentLength(Uri.parse(filePath)) ?? -1,
            path: filePath,
            thumbnail: null,
            asset: null,
            bytes: null,
            lastModified: null,
            lastAccessed: null,
          ),
        );
      }
    }
    return results;
  }

  return const [];
}
