import 'dart:async';
import 'dart:convert';

typedef McpToolHandler = Future<McpToolResult> Function(
    Map<String, Object?> args);

class McpTool {
  McpTool({
    required this.name,
    required this.description,
    required this.inputSchema,
    required this.handler,
  });

  final String name;
  final String description;
  final Map<String, Object?> inputSchema;
  final McpToolHandler handler;

  Map<String, Object?> get descriptor => {
        'name': name,
        'description': description,
        'inputSchema': inputSchema,
      };
}

class McpToolResult {
  McpToolResult.json(Map<String, Object?> data)
      : content = [
          {'type': 'text', 'text': jsonEncode(data)}
        ],
        isError = false;

  McpToolResult.image(String base64Png)
      : content = [
          {'type': 'image', 'data': base64Png, 'mimeType': 'image/png'}
        ],
        isError = false;

  McpToolResult.error(String message)
      : content = [
          {'type': 'text', 'text': message}
        ],
        isError = true;

  final List<Map<String, Object?>> content;
  final bool isError;

  Map<String, Object?> toJson() => {'content': content, 'isError': isError};
}

/// Minimal MCP server over newline-delimited JSON-RPC 2.0 (stdio framing).
class McpServer {
  McpServer({
    required this.name,
    required this.version,
    required List<McpTool> tools,
  }) : _tools = {for (final t in tools) t.name: t};

  final String name;
  final String version;
  final Map<String, McpTool> _tools;

  /// Returns the response line, or null when [line] is a notification.
  Future<String?> handleLine(String line) async {
    Object? id;
    try {
      final message = (jsonDecode(line) as Map).cast<String, Object?>();
      id = message['id'];
      final method = message['method'] as String?;
      final params =
          (message['params'] as Map?)?.cast<String, Object?>() ?? {};
      final isNotification = id == null;

      switch (method) {
        case 'initialize':
          return _result(id, {
            'protocolVersion':
                params['protocolVersion'] ?? '2025-06-18',
            'capabilities': {'tools': <String, Object?>{}},
            'serverInfo': {'name': name, 'version': version},
          });
        case 'notifications/initialized':
        case 'notifications/cancelled':
          return null;
        case 'ping':
          return _result(id, <String, Object?>{});
        case 'tools/list':
          return _result(id, {
            'tools': [for (final t in _tools.values) t.descriptor]
          });
        case 'tools/call':
          final toolName = params['name'] as String?;
          final tool = _tools[toolName];
          if (tool == null) {
            return _error(id, -32602, 'Unknown tool: $toolName');
          }
          final args =
              (params['arguments'] as Map?)?.cast<String, Object?>() ?? {};
          McpToolResult result;
          try {
            result = await tool.handler(args);
          } catch (e) {
            result = McpToolResult.error(e.toString());
          }
          return _result(id, result.toJson());
        default:
          return isNotification
              ? null
              : _error(id, -32601, 'Method not found: $method');
      }
    } on FormatException catch (e) {
      return _error(id, -32700, 'Parse error: ${e.message}');
    }
  }

  String _result(Object? id, Map<String, Object?> result) =>
      jsonEncode({'jsonrpc': '2.0', 'id': id, 'result': result});

  String _error(Object? id, int code, String message) => jsonEncode({
        'jsonrpc': '2.0',
        'id': id,
        'error': {'code': code, 'message': message}
      });
}
