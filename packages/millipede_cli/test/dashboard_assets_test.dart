import 'package:millipede_cli/src/dashboard/assets.dart';
import 'package:test/test.dart';

void main() {
  test('index page fetches the sessions API', () {
    expect(indexHtml, contains('/api/sessions'));
    expect(indexHtml, contains('<!DOCTYPE html>'));
  });

  test('report page fetches a session and renders steps', () {
    expect(reportHtml, contains('/api/sessions/'));
    expect(reportHtml, contains('class="steps"'));
    expect(reportHtml, contains('/shots/'));
  });

  test('report Logs tab formats log entries as objects (not bare join)', () {
    // Regression guard: probe returns logs as objects with ts/level/message keys.
    // The JS must use a per-entry formatter, not a bare logs.join('\n').
    expect(reportHtml, contains('l.message'));
    expect(reportHtml, isNot(contains("logs.join('\\n')")));
  });
}
