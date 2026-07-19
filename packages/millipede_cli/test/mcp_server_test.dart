import 'dart:convert';

import 'package:millipede_cli/src/mcp_server.dart';
import 'package:test/test.dart';

McpServer _server() => McpServer(
      name: 'millipede',
      version: '0.1.0',
      tools: [
        McpTool(
          name: 'echo',
          description: 'echoes its input',
          inputSchema: {
            'type': 'object',
            'properties': {
              'msg': {'type': 'string'}
            },
          },
          handler: (args) async => McpToolResult.json({'echo': args['msg']}),
        ),
        McpTool(
          name: 'boom',
          description: 'always fails',
          inputSchema: {'type': 'object'},
          handler: (_) async => throw StateError('kaboom'),
        ),
      ],
    );

Future<Map<String, Object?>> _call(
    McpServer s, Map<String, Object?> request) async {
  final line = await s.handleLine(jsonEncode(request));
  return (jsonDecode(line!) as Map).cast<String, Object?>();
}

void main() {
  test('initialize echoes protocol version and server info', () async {
    final res = await _call(_server(), {
      'jsonrpc': '2.0',
      'id': 1,
      'method': 'initialize',
      'params': {
        'protocolVersion': '2025-06-18',
        'capabilities': {},
        'clientInfo': {'name': 'test', 'version': '0'},
      },
    });
    final result = res['result']! as Map;
    expect(result['protocolVersion'], '2025-06-18');
    expect((result['serverInfo']! as Map)['name'], 'millipede');
    expect((result['capabilities']! as Map).containsKey('tools'), isTrue);
  });

  test('notifications return null (no response)', () async {
    final line = await _server()
        .handleLine(jsonEncode({
      'jsonrpc': '2.0',
      'method': 'notifications/initialized',
    }));
    expect(line, isNull);
  });

  test('tools/list returns descriptors', () async {
    final res = await _call(_server(),
        {'jsonrpc': '2.0', 'id': 2, 'method': 'tools/list'});
    final tools = ((res['result']! as Map)['tools']! as List)
        .cast<Map<String, Object?>>();
    expect(tools.map((t) => t['name']), containsAll(['echo', 'boom']));
    expect(tools.first['inputSchema'], isA<Map<String, Object?>>());
  });

  test('tools/call runs the handler and wraps JSON text content', () async {
    final res = await _call(_server(), {
      'jsonrpc': '2.0',
      'id': 3,
      'method': 'tools/call',
      'params': {
        'name': 'echo',
        'arguments': {'msg': 'hi'}
      },
    });
    final result = res['result']! as Map;
    expect(result['isError'], false);
    final content = (result['content']! as List).first as Map;
    expect(content['type'], 'text');
    expect(jsonDecode(content['text']! as String), {'echo': 'hi'});
  });

  test('handler exception becomes in-band isError result', () async {
    final res = await _call(_server(), {
      'jsonrpc': '2.0',
      'id': 4,
      'method': 'tools/call',
      'params': {'name': 'boom', 'arguments': <String, Object?>{}},
    });
    final result = res['result']! as Map;
    expect(result['isError'], true);
    expect(((result['content']! as List).first as Map)['text'],
        contains('kaboom'));
  });

  test('unknown tool is -32602, unknown method is -32601, bad json is -32700',
      () async {
    final s = _server();
    final badTool = await _call(s, {
      'jsonrpc': '2.0',
      'id': 5,
      'method': 'tools/call',
      'params': {'name': 'nope', 'arguments': <String, Object?>{}},
    });
    expect((badTool['error']! as Map)['code'], -32602);

    final badMethod = await _call(
        s, {'jsonrpc': '2.0', 'id': 6, 'method': 'resources/list'});
    expect((badMethod['error']! as Map)['code'], -32601);

    final badJson = await s.handleLine('{not json');
    expect(((jsonDecode(badJson!) as Map)['error'] as Map)['code'], -32700);
  });

  test('non-object JSON (42, [], string) → parse error, no throw', () async {
    final s = _server();
    for (final bad in ['42', '[]', '"x"', 'true', 'null']) {
      final line = await s.handleLine(bad);
      expect(line, isNotNull, reason: 'input: $bad');
      final code = ((jsonDecode(line!) as Map)['error'] as Map)['code'];
      expect(code, anyOf(-32700, -32600), reason: 'input: $bad');
    }
  });

  test('type-mismatched method field → error, no throw', () async {
    final s = _server();
    final line = await s.handleLine('{"jsonrpc":"2.0","id":1,"method":42}');
    expect(line, isNotNull);
    final err = (jsonDecode(line!) as Map)['error'] as Map;
    expect(err['code'], anyOf(-32700, -32600));
  });

  test('type-mismatched tool name field → error, no throw', () async {
    final s = _server();
    final line = await s.handleLine(
        '{"jsonrpc":"2.0","id":1,"method":"tools/call","params":{"name":42}}');
    expect(line, isNotNull);
    final err = (jsonDecode(line!) as Map)['error'] as Map;
    expect(err['code'], anyOf(-32700, -32602, -32600));
  });

  test('image results carry base64 data and mime type', () async {
    final s = McpServer(name: 'm', version: '0', tools: [
      McpTool(
        name: 'shot',
        description: 'img',
        inputSchema: {'type': 'object'},
        handler: (_) async => McpToolResult.image('aGVsbG8='),
      ),
    ]);
    final res = await _call(s, {
      'jsonrpc': '2.0',
      'id': 7,
      'method': 'tools/call',
      'params': {'name': 'shot', 'arguments': <String, Object?>{}},
    });
    final content =
        ((res['result']! as Map)['content']! as List).first as Map;
    expect(content['type'], 'image');
    expect(content['data'], 'aGVsbG8=');
    expect(content['mimeType'], 'image/png');
  });

  test('McpToolResult.payload exposes the underlying data', () {
    expect(McpToolResult.json({'a': 1}).payload, {'a': 1});
    expect(McpToolResult.image('aGk=').payload, {'image': true});
    expect(McpToolResult.error('boom').payload, {'error': 'boom'});
  });
}
