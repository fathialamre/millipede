import 'app_runner.dart';
import 'device_lister.dart';
import 'mcp_server.dart';
import 'vm_bridge.dart';

class MilliSession {
  MilliSession({
    required this.runner,
    required this.bridge,
    required this.projectPath,
    required this.deviceLister,
    this.deviceId,
  });

  final AppRunner runner;
  final VmBridge bridge;
  final String projectPath;
  final DeviceLister deviceLister;
  final String? deviceId;

  /// Set to [true] once the app has been successfully booted; reset on stop.
  bool everBooted = false;
}

Map<String, Object?> _schema(Map<String, Object?> properties,
        [List<String> required = const []]) =>
    {
      'type': 'object',
      'properties': properties,
      if (required.isNotEmpty) 'required': required,
    };

String _str(Object? value, [String fallback = '']) =>
    value?.toString() ?? fallback;

List<McpTool> buildTools(MilliSession session) {
  Future<McpToolResult> passthrough(String method,
      [Map<String, String> args = const {}]) async {
    if (session.everBooted && !session.runner.isRunning) {
      return McpToolResult.json({
        'error': {
          'code': 'app_terminated',
          'message': 'The app process has exited. Recent output:\n'
              '${session.runner.diagnosticsTail}\nCall boot to relaunch.',
        }
      });
    }
    return McpToolResult.json(await session.bridge.callExt(method, args));
  }

  return [
    McpTool(
      name: 'list_devices',
      description:
          'List available devices/simulators (id, name, platform, emulator). '
          'Call before boot to pick a device.',
      inputSchema: _schema({}),
      handler: (_) async {
        final devices = await session.deviceLister.list();
        return McpToolResult.json({'devices': devices});
      },
    ),
    McpTool(
      name: 'boot',
      description:
          'Start the Flutter app (flutter run --debug) and connect to its '
          'millipede probe. Must be called before any other tool.',
      inputSchema: _schema({
        'device': {
          'type': 'string',
          'description': 'Device id override (defaults to CLI --device).'
        },
      }),
      handler: (args) async {
        session.everBooted = true;
        final result = await session.runner.boot(
          projectPath: session.projectPath,
          deviceId: (args['device'] as String?) ?? session.deviceId,
        );
        await session.bridge.connect(result.wsUri);
        final ping = await session.bridge.callExt('ping');
        return McpToolResult.json({
          'booted': true,
          'appId': result.appId,
          'probe': ping,
        });
      },
    ),
    McpTool(
      name: 'stop',
      description: 'Stop the running app and disconnect.',
      inputSchema: _schema({}),
      handler: (_) async {
        await session.bridge.disconnect();
        await session.runner.stop();
        session.everBooted = false;
        return McpToolResult.json({'stopped': true});
      },
    ),
    McpTool(
      name: 'snapshot',
      description:
          'Current screen as ~15-25 labeled elements (id, type, label, '
          'text, rect). Ids go stale after the UI changes — re-snapshot.',
      inputSchema: _schema({}),
      handler: (_) => passthrough('snapshot'),
    ),
    McpTool(
      name: 'tap',
      description: 'Tap an element by snapshot id (real pointer events).',
      inputSchema: _schema({
        'id': {'type': 'string', 'description': 'Element id, e.g. m3'},
      }, [
        'id'
      ]),
      handler: (args) => passthrough('tap', {'id': _str(args['id'])}),
    ),
    McpTool(
      name: 'type',
      description: 'Focus a text field by id and type text into it.',
      inputSchema: _schema({
        'id': {'type': 'string'},
        'text': {'type': 'string'},
      }, [
        'id',
        'text'
      ]),
      handler: (args) => passthrough(
          'type', {'id': _str(args['id']), 'text': _str(args['text'])}),
    ),
    McpTool(
      name: 'scroll',
      description:
          'Drag-scroll a scrollable element. dy > 0 scrolls content down.',
      inputSchema: _schema({
        'id': {'type': 'string'},
        'dy': {'type': 'number', 'description': 'Pixels, default 300'},
      }, [
        'id'
      ]),
      handler: (args) => passthrough('scroll',
          {'id': _str(args['id']), 'dy': _str(args['dy'], '300')}),
    ),
    McpTool(
      name: 'long_press',
      description:
          'Long-press an element by id (context menus, reorder handles). '
          'hold_ms defaults to 600 (must exceed ~500ms).',
      inputSchema: _schema({
        'id': {'type': 'string'},
        'hold_ms': {'type': 'number', 'description': 'Default 600'},
      }, [
        'id'
      ]),
      handler: (args) => passthrough('longPress',
          {'id': _str(args['id']), 'holdMs': _str(args['hold_ms'], '600')}),
    ),
    McpTool(
      name: 'double_tap',
      description: 'Double-tap an element by id.',
      inputSchema: _schema({
        'id': {'type': 'string'},
      }, [
        'id'
      ]),
      handler: (args) => passthrough('doubleTap', {'id': _str(args['id'])}),
    ),
    McpTool(
      name: 'swipe',
      description:
          'Swipe an element in a direction — for Dismissible (swipe-to-'
          'delete), PageView, carousels. distance defaults to 200 px; '
          'increase for wide targets.',
      inputSchema: _schema({
        'id': {'type': 'string'},
        'direction': {
          'type': 'string',
          'enum': ['up', 'down', 'left', 'right'],
        },
        'distance': {'type': 'number', 'description': 'Pixels, default 200'},
      }, [
        'id',
        'direction'
      ]),
      handler: (args) => passthrough('swipe', {
        'id': _str(args['id']),
        'direction': _str(args['direction']),
        'distance': _str(args['distance'], '200'),
      }),
    ),
    McpTool(
      name: 'drag',
      description:
          'Drag an element onto another (to_id). For ReorderableListView '
          'pass hold_ms≈600 to trigger the long-press pickup.',
      inputSchema: _schema({
        'id': {'type': 'string'},
        'to_id': {'type': 'string', 'description': 'Destination element id'},
        'hold_ms': {'type': 'number', 'description': 'Default 0; ~600 for reorder'},
      }, [
        'id',
        'to_id'
      ]),
      handler: (args) => passthrough('drag', {
        'id': _str(args['id']),
        'toId': _str(args['to_id']),
        'holdMs': _str(args['hold_ms'], '0'),
      }),
    ),
    McpTool(
      name: 'pinch',
      description:
          'Pinch-zoom an element. scale>1 zooms in, <1 zooms out '
          '(InteractiveViewer, maps, images).',
      inputSchema: _schema({
        'id': {'type': 'string'},
        'scale': {'type': 'number', 'description': 'e.g. 2.0 in, 0.5 out'},
      }, [
        'id',
        'scale'
      ]),
      handler: (args) => passthrough('pinch',
          {'id': _str(args['id']), 'scale': _str(args['scale'])}),
    ),
    McpTool(
      name: 'wait_for_route',
      description:
          'Wait until navigation settles after an action. Returns '
          '{route, changed}. Never hangs (default timeout 10s). '
          'Pass from_route (the route before the action) to correctly '
          'detect navigations that completed before this call arrived.',
      inputSchema: _schema({
        'timeout_ms': {'type': 'number'},
        'from_route': {
          'type': 'string',
          'description': 'Route before the action (e.g. snap[\'route\']). '
              'Fixes race where fast navigation settles before this call.',
        },
      }),
      handler: (args) => passthrough('waitForRoute', {
        'timeoutMs': _str(args['timeout_ms'], '10000'),
        if (args['from_route'] != null) 'fromRoute': _str(args['from_route']),
      }),
    ),
    McpTool(
      name: 'get_logs',
      description:
          'Recent app logs (debugPrint, Flutter errors, MilliLog).',
      inputSchema: _schema({
        'limit': {'type': 'number', 'description': 'Default 50'},
      }),
      handler: (args) =>
          passthrough('logs', {'limit': _str(args['limit'], '50')}),
    ),
    McpTool(
      name: 'get_network',
      description:
          'Recent HTTP calls: method, url, status, durationMs. Use to '
          'verify outcomes, not just gestures.',
      inputSchema: _schema({
        'limit': {'type': 'number', 'description': 'Default 30'},
      }),
      handler: (args) =>
          passthrough('network', {'limit': _str(args['limit'], '30')}),
    ),
    McpTool(
      name: 'screenshot',
      description: 'PNG screenshot of the current screen (diagnostics).',
      inputSchema: _schema({}),
      handler: (_) async {
        final result = await session.bridge.callExt('screenshot');
        final png = result['png'] as String?;
        if (png == null) {
          return McpToolResult.error(
              'screenshot failed: ${result['error'] ?? result}');
        }
        return McpToolResult.image(png);
      },
    ),
  ];
}
