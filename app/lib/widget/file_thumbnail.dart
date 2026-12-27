import 'dart:io';
import 'dart:ui';

import 'package:common/model/file_type.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:localsend_app/model/cross_file.dart';
import 'package:localsend_app/util/file_path_helper.dart';
import 'package:localsend_app/util/file_type_ext.dart';
import 'package:localsend_app/widget/apk_file_thumbnail.dart';
import 'package:uri_content/uri_content.dart';
import 'package:wechat_assets_picker/wechat_assets_picker.dart';

const double defaultThumbnailSize = 50;

class SmartFileThumbnail extends StatelessWidget {
  final Uint8List? bytes;
  final AssetEntity? asset;
  final String? path;
  final FileType fileType;
  final String? fileName;
  final double size;

  const SmartFileThumbnail({
    super.key,
    required this.bytes,
    required this.asset,
    required this.path,
    required this.fileType,
    this.fileName,
    this.size = defaultThumbnailSize,
  });

  factory SmartFileThumbnail.fromCrossFile(
    CrossFile file, {
    Key? key,
    double size = defaultThumbnailSize,
  }) {
    return SmartFileThumbnail(
      key: key,
      bytes: file.thumbnail,
      asset: file.asset,
      path: file.path,
      fileType: file.fileType,
      fileName: file.name,
      size: size,
    );
  }

  @override
  Widget build(BuildContext context) {
    final resolvedName = fileName ?? path?.fileName;
    if (bytes != null) {
      return MemoryThumbnail(
        bytes: bytes,
        fileType: fileType,
        fileName: resolvedName,
        size: size,
      );
    } else if (asset != null) {
      return AssetThumbnail(
        asset: asset!,
        fileType: fileType,
        fileName: resolvedName,
        size: size,
      );
    } else if (_isApkPath(path, fileType)) {
      return ApkPathThumbnail(path: path!, size: size);
    } else {
      return FilePathThumbnail(
        path: path,
        fileType: fileType,
        fileName: resolvedName,
        size: size,
      );
    }
  }
}

class AssetThumbnail extends StatelessWidget {
  final AssetEntity asset;
  final FileType fileType;
  final String? fileName;
  final double size;

  const AssetThumbnail({
    super.key,
    required this.asset,
    required this.fileType,
    this.fileName,
    this.size = defaultThumbnailSize,
  });

  @override
  Widget build(BuildContext context) {
    final semantic = fileType.resolveSemanticStyle(
      fileName: fileName,
      brightness: Theme.of(context).brightness,
    );
    return _Thumbnail(
      thumbnail: AssetEntityImage(
        asset,
        isOriginal: false,
        thumbnailSize: const ThumbnailSize.square(64),
        thumbnailFormat: ThumbnailFormat.jpeg,
      ),
      semantic: semantic,
      size: size,
    );
  }
}

class FilePathThumbnail extends StatelessWidget {
  final String? path;
  final FileType fileType;
  final String? fileName;
  final double size;

  const FilePathThumbnail({
    super.key,
    required this.path,
    required this.fileType,
    this.fileName,
    this.size = defaultThumbnailSize,
  });

  @override
  Widget build(BuildContext context) {
    if (_isApkPath(path, fileType)) {
      return ApkPathThumbnail(path: path!, size: size);
    }
    final resolvedName = fileName ?? path?.fileName;
    final semantic = fileType.resolveSemanticStyle(
      fileName: resolvedName,
      brightness: Theme.of(context).brightness,
    );
    final Widget? thumbnail;
    if (path != null && fileType == FileType.image) {
      if (path!.startsWith('content://')) {
        thumbnail = Image(
          image: ResizeImage.resizeIfNeeded(
            64,
            null,
            _ContentUriImage(Uri.parse(path!)),
          ),
          errorBuilder: (_, __, ___) => _SemanticPlaceholder(semantic: semantic, size: size),
        );
      } else {
        thumbnail = Image.file(
          File(path!),
          cacheWidth: 64, // reduce memory with low cached size; do not set cacheHeight because the image must keep its ratio
          errorBuilder: (_, __, ___) => _SemanticPlaceholder(semantic: semantic, size: size),
        );
      }
    } else {
      thumbnail = null;
    }

    return _Thumbnail(
      thumbnail: thumbnail,
      semantic: semantic,
      size: size,
    );
  }
}

class MemoryThumbnail extends StatelessWidget {
  final Uint8List? bytes;
  final FileType fileType;
  final String? fileName;
  final double size;

  const MemoryThumbnail({
    super.key,
    required this.bytes,
    required this.fileType,
    this.fileName,
    this.size = defaultThumbnailSize,
  });

  @override
  Widget build(BuildContext context) {
    final semantic = fileType.resolveSemanticStyle(
      fileName: fileName,
      brightness: Theme.of(context).brightness,
    );
    final Widget? thumbnail;
    if (bytes != null) {
      final cacheWidth = (size * MediaQuery.devicePixelRatioOf(context)).round().clamp(1, 512);
      thumbnail = Image.memory(
        bytes!,
        cacheWidth: cacheWidth,
        errorBuilder: (_, __, ___) => _SemanticPlaceholder(semantic: semantic, size: size),
      );
    } else {
      thumbnail = null;
    }

    return _Thumbnail(
      thumbnail: thumbnail,
      semantic: semantic,
      size: size,
      fit: fileType == FileType.apk ? BoxFit.contain : BoxFit.cover,
    );
  }
}

class _Thumbnail extends StatelessWidget {
  final Widget? thumbnail;
  final FileSemanticStyle semantic;
  final double size;
  final BoxFit fit;

  const _Thumbnail({
    required this.thumbnail,
    required this.semantic,
    this.size = defaultThumbnailSize,
    this.fit = BoxFit.cover,
  });

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: size,
      height: size,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(10),
        child: ColoredBox(
          color: semantic.background,
          child: thumbnail == null
              ? _SemanticPlaceholder(semantic: semantic, size: size)
              : FittedBox(
                  fit: fit,
                  clipBehavior: Clip.hardEdge,
                  child: thumbnail,
                ),
        ),
      ),
    );
  }
}

class _SemanticPlaceholder extends StatelessWidget {
  final FileSemanticStyle semantic;
  final double size;

  const _SemanticPlaceholder({
    required this.semantic,
    required this.size,
  });

  @override
  Widget build(BuildContext context) {
    final badge = semantic.badgeLabel;
    final showBadge = badge != null && badge.isNotEmpty && size >= 36;
    return SizedBox(
      width: size,
      height: size,
      child: Stack(
        alignment: Alignment.center,
        children: [
          Padding(
            padding: EdgeInsets.only(bottom: showBadge ? 10 : 0),
            child: Icon(
              semantic.icon,
              size: showBadge ? size * 0.44 : size * 0.56,
              color: semantic.foreground,
            ),
          ),
          if (showBadge)
            Positioned(
              left: 3,
              right: 3,
              bottom: 3,
              child: Center(
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 1),
                  decoration: BoxDecoration(
                    color: semantic.foreground.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(4),
                  ),
                  child: Text(
                    badge,
                    maxLines: 1,
                    overflow: TextOverflow.clip,
                    softWrap: false,
                    style: TextStyle(
                      fontSize: 9,
                      height: 1.05,
                      fontWeight: FontWeight.w700,
                      letterSpacing: 0.3,
                      color: semantic.foreground,
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

bool _isApkPath(String? path, FileType fileType) {
  if (path == null || path.isEmpty) {
    return false;
  }
  if (fileType == FileType.apk) {
    return true;
  }
  return path.fileName.guessFileType() == FileType.apk;
}

class _ContentUriImage extends ImageProvider<Uri> {
  final Uri uri;

  _ContentUriImage(this.uri);

  @override
  Future<Uri> obtainKey(ImageConfiguration configuration) {
    return SynchronousFuture<Uri>(uri);
  }

  @override
  ImageStreamCompleter loadImage(Uri key, ImageDecoderCallback decode) {
    return MultiFrameImageStreamCompleter(
      // ignore: discarded_futures
      codec: _loadAsync(key, decode),
      scale: 1,
      informationCollector: () sync* {
        yield ErrorDescription('ContentUriImage: $uri');
      },
    );
  }

  Future<Codec> _loadAsync(Uri key, ImageDecoderCallback decode) async {
    final bytes = await UriContent().from(key);
    return decode(await ImmutableBuffer.fromUint8List(bytes));
  }
}
