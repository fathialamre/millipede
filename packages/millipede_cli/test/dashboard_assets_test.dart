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
}
