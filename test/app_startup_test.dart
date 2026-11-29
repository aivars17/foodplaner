import 'package:flutter/widgets.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:foodplaner/app.dart';

void main() {
  testWidgets('first frame (store still loading) renders without errors',
      (tester) async {
    FlutterSecureStorage.setMockInitialValues({});
    await tester.pumpWidget(
        const FoodPlanerApp(storePath: '/nonexistent/foodplaner-test.json'));
    expect(tester.takeException(), isNull);
    expect(find.byType(Directionality), findsWidgets);
  });
}
