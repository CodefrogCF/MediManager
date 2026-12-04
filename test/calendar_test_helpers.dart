import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// Scroll the outer page independently of the calendar's two scroll axes.
Future<void> scrollCalendarPage(
  WidgetTester tester, {
  bool toTop = false,
}) async {
  final page = find.byType(CustomScrollView);
  final scroll = find
      .descendant(of: page, matching: find.byType(Scrollable))
      .first;
  final position = tester.state<ScrollableState>(scroll).position;
  position.jumpTo(toTop ? 0 : position.maxScrollExtent);
  await tester.pumpAndSettle();
}
