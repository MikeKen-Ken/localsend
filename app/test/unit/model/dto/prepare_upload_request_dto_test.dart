import 'package:common/model/device.dart';
import 'package:common/model/dto/file_dto.dart';
import 'package:common/model/dto/info_dto.dart';
import 'package:common/model/dto/info_register_dto.dart';
import 'package:common/model/dto/multicast_dto.dart';
import 'package:common/model/dto/prepare_upload_request_dto.dart';
import 'package:common/model/dto/prepare_upload_response_dto.dart';
import 'package:common/model/dto/pulsedrop_capabilities.dart';
import 'package:common/model/file_type.dart';
import 'package:dart_mappable/dart_mappable.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  MapperContainer.globals.use(const FileDtoMapper());

  group('parse PrepareUploadRequestDto', () {
    test('should parse valid enums', () {
      final dto = {
        'info': {
          'alias': 'Nice Banana',
          'deviceModel': 'Samsung',
          'deviceType': 'mobile',
        },
        'files': {
          'some id': {
            'id': 'some id',
            'fileName': 'another image.jpg',
            'size': 1234,
            'fileType': 'image',
            'preview': '*preview data*',
          },
        },
      };
      final parsed = PrepareUploadRequestDto.fromJson(dto);
      expect(parsed.info.deviceType, DeviceType.mobile);
      expect(parsed.files.length, 1);
      expect(parsed.files.values.first.fileType, FileType.image);
    });

    test('Should fallback deviceType (simple)', () {
      final dto = {
        'alias': 'Nice Banana',
        'deviceModel': 'Samsung',
        'deviceType': 'invalidType',
      };

      final parsed = InfoRegisterDto.fromJson(dto);
      expect(parsed.deviceType, DeviceType.desktop);
    });

    test('should fallback deviceType', () {
      final dto = {
        'info': {
          'alias': 'Nice Banana',
          'deviceModel': 'Samsung',
          'deviceType': 'invalidType',
        },
        'files': {
          'some id': {
            'id': 'some id',
            'fileName': 'another image.jpg',
            'size': 1234,
            'fileType': 'image',
            'preview': '*preview data*',
          },
        },
      };
      final parsed = PrepareUploadRequestDto.fromJson(dto);
      expect(parsed.info.deviceType, DeviceType.desktop);
      expect(parsed.files.length, 1);
      expect(parsed.files.values.first.fileType, FileType.image);
    });

    test('should fallback fileType', () {
      final dto = {
        'info': {
          'alias': 'Nice Banana',
          'deviceModel': 'Samsung',
          'deviceType': 'mobile',
        },
        'files': {
          'some id': {
            'id': 'some id',
            'fileName': 'another image.jpg',
            'size': 1234,
            'fileType': 'superBigImage',
            'preview': '*preview data*',
          },
        },
      };
      final parsed = PrepareUploadRequestDto.fromJson(dto);
      expect(parsed.info.deviceType, DeviceType.mobile);
      expect(parsed.files.length, 1);
      expect(parsed.files.values.first.fileType, FileType.other);
    });

    test('should parse mime type', () {
      final dto = {
        'info': {
          'alias': 'Nice Banana',
          'deviceModel': 'Samsung',
          'deviceType': 'mobile',
        },
        'files': {
          'some id': {
            'id': 'some id',
            'fileName': 'another image.jpg',
            'size': 1234,
            'fileType': 'image/jpeg',
            'preview': '*preview data*',
          },
        },
      };
      final parsed = PrepareUploadRequestDto.fromJson(dto);
      expect(parsed.info.deviceType, DeviceType.mobile);
      expect(parsed.files.length, 1);
      expect(parsed.files.values.first.fileType, FileType.image);
    });

    test('should parse apk mime type', () {
      final dto = {
        'info': {
          'alias': 'Nice Banana',
          'deviceModel': 'Samsung',
          'deviceType': 'mobile',
        },
        'files': {
          'some id': {
            'id': 'some id',
            'fileName': 'myApk.apk',
            'size': 1234,
            'fileType': 'application/vnd.android.package-archive',
          },
        },
      };
      final parsed = PrepareUploadRequestDto.fromJson(dto);
      expect(parsed.info.deviceType, DeviceType.mobile);
      expect(parsed.files.length, 1);
      expect(parsed.files.values.first.fileType, FileType.apk);
    });

    test('should parse sha256, legacy hash, and prefer sha256 when both exist', () {
      Map<String, dynamic> buildDto(Map<String, dynamic> fileExtra) => {
            'info': {
              'alias': 'Nice Banana',
              'deviceModel': 'Samsung',
              'deviceType': 'mobile',
            },
            'files': {
              'f1': {
                'id': 'f1',
                'fileName': 'demo.bin',
                'size': 42,
                'fileType': 'application/octet-stream',
                ...fileExtra,
              },
            },
          };

      expect(
        PrepareUploadRequestDto.fromJson(buildDto({'sha256': 'rust-sha'})).files['f1']?.hash,
        'rust-sha',
      );
      expect(
        PrepareUploadRequestDto.fromJson(buildDto({'hash': 'dart-hash'})).files['f1']?.hash,
        'dart-hash',
      );
      expect(
        PrepareUploadRequestDto.fromJson(buildDto({'sha256': 'rust-sha', 'hash': 'dart-hash'})).files['f1']?.hash,
        'rust-sha',
      );
    });
  });

  group('serialize PrepareUploadRequestDto', () {
    const info = InfoRegisterDto(
      alias: 'Nice Banana',
      version: '2.0',
      deviceModel: 'Samsung',
      avatarUrl: null,
      deviceType: DeviceType.mobile,
      fingerprint: '123',
      port: 123,
      protocol: ProtocolType.http,
      download: false,
    );

    test('should serialize in mime mode', () {
      final dto = PrepareUploadRequestDto(
        info: info,
        files: {
          'some id': const FileDto(
            id: 'some id',
            fileName: 'another image.jpg',
            size: 1234,
            fileType: FileType.image,
            hash: '*hash*',
            preview: '*preview data*',
            metadata: null,
          ),
          'some id 2': FileDto(
            id: 'some id 2',
            fileName: 'my apk.apk',
            size: 1234,
            fileType: FileType.apk,
            hash: '*hash*',
            preview: '*preview data*',
            metadata: FileMetadata(
              lastModified: DateTime.utc(2020),
              lastAccessed: DateTime.utc(2021),
            ),
          ),
        },
      );
      final serialized = dto.toJson();

      expect(serialized['info']['deviceType'], 'mobile');
      expect(serialized['files'].length, 2);
      expect(serialized['files']['some id']['fileType'], 'image/jpeg');
      expect(serialized['files']['some id']['sha256'], '*hash*');
      expect(serialized['files']['some id']['hash'], '*hash*');
      expect(serialized['files']['some id 2']['fileType'], 'application/vnd.android.package-archive');
      expect(serialized['files']['some id 2']['metadata'], {
        'modified': '2020-01-01T00:00:00.000Z',
        'accessed': '2021-01-01T00:00:00.000Z',
      });
    });
  });

  test('PrepareUploadResponseDto', () {
    final parsed = PrepareUploadResponseDto.fromJson({
      'sessionId': 'some session id',
      'files': {
        'some id': 'some url',
        'some id 2': 'some url 2',
      },
    });

    expect(parsed.sessionId, 'some session id');
    expect(parsed.files.length, 2);
    expect(parsed.files['some id'], 'some url');
    expect(parsed.files['some id 2'], 'some url 2');
    expect(parsed.pulsedrop, isNull);
  });

  group('PulseDrop backward-compatible capability & prepare DTOs', () {
    test('InfoDto omits pulsedrop when null and parses it when present', () {
      const vanilla = InfoDto(
        alias: 'VanillaPeer',
        version: '2.1',
        deviceModel: 'Pixel',
        avatarUrl: null,
        deviceType: DeviceType.mobile,
        fingerprint: 'fp1',
        download: false,
      );
      final vanillaJson = vanilla.toJson();
      expect(vanillaJson.containsKey('pulsedrop'), isFalse);
      final parsedVanilla = InfoDto.fromJson(vanillaJson);
      expect(parsedVanilla.capabilities, isNull);
      expect(parsedVanilla.toDevice('10.0.0.2', 53317, true, const MulticastDiscovery()).capabilities, isNull);

      const pulse = InfoDto(
        alias: 'PulsePeer',
        version: '2.1',
        deviceModel: 'Desktop',
        avatarUrl: null,
        deviceType: DeviceType.desktop,
        fingerprint: 'fp2',
        download: true,
        capabilities: PulseDropCapabilities(
          protocol: 1,
          chunkedUpload: true,
          chunkSize: 8 * 1024 * 1024,
          sha256Skip: true,
          emptyDirs: true,
        ),
      );
      final pulseJson = pulse.toJson();
      expect(pulseJson['pulsedrop'], isA<Map<String, dynamic>>());
      final parsedPulse = InfoDto.fromJson(pulseJson);
      expect(parsedPulse.capabilities?.chunkedUpload, isTrue);
      expect(parsedPulse.capabilities?.sha256Skip, isTrue);
      expect(parsedPulse.capabilities?.emptyDirs, isTrue);
      expect(parsedPulse.toDevice('10.0.0.3', 53317, true, const MulticastDiscovery()).capabilities?.protocol, 1);
    });

    test('PrepareUploadRequestDto and PrepareUploadResponseDto omit null pulsedrop and round-trip when set', () {
      const info = InfoRegisterDto(
        alias: 'Sender',
        version: '2.1',
        deviceModel: 'PC',
        avatarUrl: null,
        deviceType: DeviceType.desktop,
        fingerprint: 'fp-s',
        port: 53317,
        protocol: ProtocolType.https,
        download: false,
      );
      const vanillaReq = PrepareUploadRequestDto(info: info, files: {});
      expect(vanillaReq.toJson().containsKey('pulsedrop'), isFalse);

      const pulseReq = PrepareUploadRequestDto(
        info: info,
        files: {},
        pulsedrop: PulseDropPrepareRequest(
          chunkedUpload: true,
          conflictCheck: true,
          emptyDirectories: ['Folder/EmptySub'],
        ),
      );
      final parsedReq = PrepareUploadRequestDto.fromJson(pulseReq.toJson());
      expect(parsedReq.pulsedrop?.chunkedUpload, isTrue);
      expect(parsedReq.pulsedrop?.conflictCheck, isTrue);
      expect(parsedReq.pulsedrop?.emptyDirectories, ['Folder/EmptySub']);

      const pulseResp = PrepareUploadResponseDto(
        sessionId: 'sess-1',
        files: {'f1': 'tok-1'},
        pulsedrop: PulseDropPrepareResponse(
          chunkedUpload: true,
          chunkSize: 8 * 1024 * 1024,
          skippedFileIds: ['f2'],
          conflictStrategy: 'skipIfSha256Match',
        ),
      );
      final parsedResp = PrepareUploadResponseDto.fromJson(pulseResp.toJson());
      expect(parsedResp.pulsedrop?.skippedFileIds, ['f2']);
      expect(parsedResp.pulsedrop?.conflictStrategy, 'skipIfSha256Match');
    });
  });
}
