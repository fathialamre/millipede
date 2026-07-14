import 'package:millipede_cli/src/vm_bridge.dart';
import 'package:test/test.dart';
import 'package:vm_service/vm_service.dart';

/// Fake VM service: implements only what VmBridge touches.
class _FakeVmService implements VmService {
  _FakeVmService({this.extensionError});

  final RPCError? extensionError;
  String? lastMethod;
  Map<String, dynamic>? lastArgs;
  String? lastIsolateId;

  @override
  Future<VM> getVM() async => VM(
        isolates: [IsolateRef(id: 'isolates/main', name: 'main')],
      );

  @override
  Future<Response> callServiceExtension(String method,
      {String? isolateId, Map<String, dynamic>? args}) async {
    if (extensionError != null) throw extensionError!;
    lastMethod = method;
    lastArgs = args;
    lastIsolateId = isolateId;
    return Response()..json = {'ok': true, 'method': method};
  }

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnimplementedError('${invocation.memberName}');
}

void main() {
  test('callExt prefixes ext.millipede. and returns response json', () async {
    final fake = _FakeVmService();
    final bridge = VmBridge(connector: (_) async => fake);
    await bridge.connect('ws://ignored');
    final result = await bridge.callExt('snapshot', {'limit': '5'});
    expect(result['ok'], true);
    expect(fake.lastMethod, 'ext.millipede.snapshot');
    expect(fake.lastArgs, {'limit': '5'});
    expect(fake.lastIsolateId, 'isolates/main');
  });

  test('method-not-found becomes ProbeMissingException with install help',
      () async {
    final fake = _FakeVmService(
        extensionError:
            RPCError('callServiceExtension', -32601, 'Method not found'));
    final bridge = VmBridge(connector: (_) async => fake);
    await bridge.connect('ws://ignored');
    try {
      await bridge.callExt('snapshot');
      fail('expected ProbeMissingException');
    } on ProbeMissingException catch (e) {
      expect(e.toString(), contains('MilliProbe.install()'));
      expect(e.toString(), contains('millipede_probe'));
    }
  });

  test('callExt before connect throws a clear StateError', () {
    final bridge = VmBridge(connector: (_) async => _FakeVmService());
    expect(() => bridge.callExt('ping'), throwsStateError);
  });
}
