import 'package:common/api_route_builder.dart';
import 'package:common/model/device.dart';
import 'package:common/model/dto/file_dto.dart';
import 'package:common/model/dto/info_dto.dart';
import 'package:common/model/dto/info_register_dto.dart';
import 'package:common/model/dto/multicast_dto.dart';
import 'package:common/model/dto/prepare_upload_request_dto.dart';
import 'package:common/model/dto/prepare_upload_response_dto.dart';
import 'package:common/model/dto/pulsedrop_capabilities.dart';
import 'package:common/model/dto/register_dto.dart';
import 'package:common/model/file_conflict_strategy.dart';
import 'package:common/model/file_type.dart';
import 'package:common/model/session_status.dart';
import 'package:dart_mappable/dart_mappable.dart';
import 'package:test/test.dart';

void main() {
  MapperContainer.globals.use(const FileDtoMapper());

  const fullCapabilities = PulseDropCapabilities(
    protocol: 1,
    chunkedUpload: true,
    chunkSize: 8 * 1024 * 1024,
    sha256Skip: true,
    emptyDirs: true,
  );

  group('Backward-compatible DTO serialization without pulsedrop', () {
    test('InfoDto omits pulsedrop key when null and parses vanilla JSON', () {
      const dto = InfoDto(
        alias: 'Vanilla',
        version: '2.1',
        deviceModel: 'Pixel',
        avatarUrl: null,
        deviceType: DeviceType.mobile,
        fingerprint: 'fp-1',
        download: false,
      );

      final json = dto.toJson();
      expect(json.containsKey('pulsedrop'), isFalse);
      expect(json.containsKey('capabilities'), isFalse);

      final parsed = InfoDto.fromJson({
        'alias': 'Vanilla',
        'version': '2.1',
        'deviceModel': 'Pixel',
        'deviceType': 'mobile',
        'fingerprint': 'fp-1',
        'download': false,
      });
      expect(parsed.capabilities, isNull);

      final device = parsed.toDevice('192.168.1.10', 53317, true, const HttpDiscovery(ip: '192.168.1.10'));
      expect(device.capabilities, isNull);
    });

    test('RegisterDto omits pulsedrop key when null and parses vanilla JSON', () {
      const dto = RegisterDto(
        alias: 'Vanilla',
        version: '2.1',
        deviceModel: 'Mac',
        avatarUrl: null,
        deviceType: DeviceType.desktop,
        fingerprint: 'fp-2',
        port: 53317,
        protocol: ProtocolType.https,
        download: false,
      );

      final json = dto.toJson();
      expect(json.containsKey('pulsedrop'), isFalse);
      expect(json.containsKey('capabilities'), isFalse);

      final parsed = RegisterDto.fromJson({
        'alias': 'Vanilla',
        'version': '2.1',
        'deviceModel': 'Mac',
        'deviceType': 'desktop',
        'fingerprint': 'fp-2',
        'port': 53317,
        'protocol': 'https',
        'download': false,
      });
      expect(parsed.capabilities, isNull);

      final device = parsed.toDevice('192.168.1.11', 53317, true, const MulticastDiscovery());
      expect(device.capabilities, isNull);
    });

    test('InfoRegisterDto omits pulsedrop key when null and parses vanilla JSON', () {
      const dto = InfoRegisterDto(
        alias: 'Vanilla',
        version: '2.0',
        deviceModel: 'Linux',
        avatarUrl: null,
        deviceType: DeviceType.desktop,
        fingerprint: 'fp-3',
        port: 53317,
        protocol: ProtocolType.http,
        download: true,
      );

      final json = dto.toJson();
      expect(json.containsKey('pulsedrop'), isFalse);
      expect(json.containsKey('capabilities'), isFalse);

      final parsed = InfoRegisterDto.fromJson({
        'alias': 'Vanilla',
        'version': '2.0',
        'deviceModel': 'Linux',
        'deviceType': 'desktop',
        'fingerprint': 'fp-3',
        'port': 53317,
        'protocol': 'http',
        'download': true,
      });
      expect(parsed.capabilities, isNull);

      final device = parsed.toDevice('192.168.1.12', 53317, false, null);
      expect(device.capabilities, isNull);
    });

    test('PrepareUploadRequestDto and PrepareUploadResponseDto omit pulsedrop when null', () {
      const req = PrepareUploadRequestDto(
        info: InfoRegisterDto(
          alias: 'Sender',
          version: '2.1',
          deviceModel: 'PC',
          avatarUrl: null,
          deviceType: DeviceType.desktop,
          fingerprint: 'fp-req',
          port: 53317,
          protocol: ProtocolType.https,
          download: false,
        ),
        files: {
          'f1': FileDto(
            id: 'f1',
            fileName: 'hello.txt',
            size: 5,
            fileType: FileType.text,
            hash: null,
            preview: null,
            metadata: null,
          ),
        },
      );

      final reqJson = req.toJson();
      expect(reqJson.containsKey('pulsedrop'), isFalse);
      expect((reqJson['info'] as Map<String, dynamic>).containsKey('pulsedrop'), isFalse);

      final parsedReq = PrepareUploadRequestDto.fromJson(reqJson);
      expect(parsedReq.pulsedrop, isNull);

      const res = PrepareUploadResponseDto(
        sessionId: 'sess-1',
        files: {'f1': 'tok-1'},
      );
      final resJson = res.toJson();
      expect(resJson.containsKey('pulsedrop'), isFalse);

      final parsedRes = PrepareUploadResponseDto.fromJson(resJson);
      expect(parsedRes.pulsedrop, isNull);
    });
  });

  group('PulseDrop capabilities & prepare DTOs when present', () {
    test('InfoDto / RegisterDto / InfoRegisterDto serialize under "pulsedrop" and map to Device', () {
      const info = InfoDto(
        alias: 'PulsePC',
        version: '2.1',
        deviceModel: 'Windows',
        avatarUrl: null,
        deviceType: DeviceType.desktop,
        fingerprint: 'fp-p1',
        download: true,
        capabilities: fullCapabilities,
      );
      final infoJson = info.toJson();
      expect(infoJson['pulsedrop'], isA<Map<String, dynamic>>());
      expect(InfoDto.fromJson(infoJson).capabilities, fullCapabilities);
      expect(
        InfoDto.fromJson(infoJson).toDevice('192.168.1.20', 53317, true, const HttpDiscovery(ip: '192.168.1.20')).capabilities,
        fullCapabilities,
      );

      const reg = RegisterDto(
        alias: 'PulsePC',
        version: '2.1',
        deviceModel: 'Windows',
        avatarUrl: null,
        deviceType: DeviceType.desktop,
        fingerprint: 'fp-p2',
        port: 53317,
        protocol: ProtocolType.https,
        download: true,
        capabilities: fullCapabilities,
      );
      final regJson = reg.toJson();
      expect(regJson['pulsedrop'], isA<Map<String, dynamic>>());
      expect(RegisterDto.fromJson(regJson).capabilities, fullCapabilities);
      expect(
        RegisterDto.fromJson(regJson).toDevice('192.168.1.20', 53317, true, const MulticastDiscovery()).capabilities,
        fullCapabilities,
      );

      const infoReg = InfoRegisterDto(
        alias: 'PulsePC',
        version: '2.1',
        deviceModel: 'Windows',
        avatarUrl: null,
        deviceType: DeviceType.desktop,
        fingerprint: 'fp-p3',
        port: 53317,
        protocol: ProtocolType.https,
        download: true,
        capabilities: fullCapabilities,
      );
      final infoRegJson = infoReg.toJson();
      expect(infoRegJson['pulsedrop'], isA<Map<String, dynamic>>());
      expect(InfoRegisterDto.fromJson(infoRegJson).capabilities, fullCapabilities);
      expect(
        InfoRegisterDto.fromJson(infoRegJson).toDevice('192.168.1.20', 53317, true, null).capabilities,
        fullCapabilities,
      );
    });

    test('PulseDropCapabilities handles partial JSON with safe defaults', () {
      final partial = PulseDropCapabilities.fromJson({'protocol': 1, 'chunkedUpload': true});
      expect(partial.protocol, 1);
      expect(partial.chunkedUpload, isTrue);
      expect(partial.chunkSize, 8 * 1024 * 1024);
      expect(partial.sha256Skip, isFalse);
      expect(partial.emptyDirs, isFalse);
    });

    test('PrepareUploadRequestDto & PrepareUploadResponseDto round-trip with pulsedrop', () {
      const req = PrepareUploadRequestDto(
        info: InfoRegisterDto(
          alias: 'PulseSender',
          version: '2.1',
          deviceModel: 'Win',
          avatarUrl: null,
          deviceType: DeviceType.desktop,
          fingerprint: 'fp-s',
          port: 53317,
          protocol: ProtocolType.https,
          download: false,
          capabilities: fullCapabilities,
        ),
        files: {},
        pulsedrop: PulseDropPrepareRequest(
          chunkedUpload: true,
          conflictCheck: true,
          emptyDirectories: ['Photos/2026', 'EmptyDir'],
        ),
      );

      final reqJson = req.toJson();
      final decodedReq = PrepareUploadRequestDto.fromJson(reqJson);
      expect(decodedReq.pulsedrop?.chunkedUpload, isTrue);
      expect(decodedReq.pulsedrop?.conflictCheck, isTrue);
      expect(decodedReq.pulsedrop?.emptyDirectories, ['Photos/2026', 'EmptyDir']);

      const res = PrepareUploadResponseDto(
        sessionId: 's-1',
        files: {'f2': 'tok-2'},
        pulsedrop: PulseDropPrepareResponse(
          chunkedUpload: true,
          chunkSize: 8 * 1024 * 1024,
          skippedFileIds: ['f1'],
          conflictStrategy: 'skipIfSha256Match',
        ),
      );
      final resJson = res.toJson();
      final decodedRes = PrepareUploadResponseDto.fromJson(resJson);
      expect(decodedRes.pulsedrop?.chunkedUpload, isTrue);
      expect(decodedRes.pulsedrop?.chunkSize, 8 * 1024 * 1024);
      expect(decodedRes.pulsedrop?.skippedFileIds, ['f1']);
      expect(decodedRes.pulsedrop?.conflictStrategy, 'skipIfSha256Match');

      const resNoStrategy = PrepareUploadResponseDto(
        sessionId: 's-2',
        files: {},
        pulsedrop: PulseDropPrepareResponse(chunkedUpload: false),
      );
      final resNoStrategyJson = resNoStrategy.toJson();
      expect((resNoStrategyJson['pulsedrop'] as Map<String, dynamic>).containsKey('conflictStrategy'), isFalse);
    });

    test('Device copyWith and equality include capabilities', () {
      final a = Device.empty.copyWith(alias: 'A', capabilities: fullCapabilities);
      final b = Device.empty.copyWith(alias: 'A', capabilities: fullCapabilities);
      final c = Device.empty.copyWith(alias: 'A');
      expect(a, equals(b));
      expect(a, isNot(equals(c)));
      expect(a.copyWith(capabilities: null), equals(c));
    });

    test('SessionStatus, FileConflictStrategy, and ApiRoute include Wave 3 entries', () {
      expect(SessionStatus.values, contains(SessionStatus.paused));
      expect(FileConflictStrategyMapper.fromValue('unknown'), FileConflictStrategy.rename);
      expect(FileConflictStrategyMapper.fromValue('overwrite'), FileConflictStrategy.overwrite);
      expect(FileConflictStrategyMapper.fromValue('skipIfSha256Match'), FileConflictStrategy.skipIfSha256Match);
      expect(ApiRoute.uploadStatus.v2, '/api/localsend/v2/upload-status');
      expect(ApiRoute.uploadChunk.v2, '/api/localsend/v2/upload-chunk');
      expect(ApiRoute.uploadFinish.v2, '/api/localsend/v2/upload-finish');
      expect(ApiRoute.pause.v2, '/api/localsend/v2/pause');
    });
  });
}
