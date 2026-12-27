import 'package:flutter_test/flutter_test.dart';
import 'package:ai_dj_studio/main.dart';

void main() {
  testWidgets('AI DJ Studio home screen renders', (tester) async {
    await tester.pumpWidget(const AiDjApp());

    expect(find.text('AI DJ STUDIO'), findsOneWidget);
    expect(find.text('YOUR MUSIC. YOUR SET.'), findsOneWidget);
    expect(find.text('LOAD NEXT DECK FOR MANUAL MIX'), findsOneWidget);
    expect(find.text('TRANSITION LENGTH'), findsOneWidget);
    expect(find.text('Your queue is empty. Add audio files to begin.'),
        findsOneWidget);
  });
}
