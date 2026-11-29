import 'dart:typed_data';

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pathplanner/pages/project/project_item_card.dart';
import 'package:pathplanner/util/wpimath/geometry.dart';
import 'package:pathplanner/widgets/field_image.dart';
import 'package:pathplanner/widgets/renamable_title.dart';

// 1x1 transparent PNG bytes so asset images load cleanly in widget tests.
final Uint8List _transparentPng = Uint8List.fromList(<int>[
  0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, 0x00, 0x00, 0x00, 0x0D,
  0x49, 0x48, 0x44, 0x52, 0x00, 0x00, 0x00, 0x01, 0x00, 0x00, 0x00, 0x01,
  0x08, 0x06, 0x00, 0x00, 0x00, 0x1F, 0x15, 0xC4, 0x89, 0x00, 0x00, 0x00,
  0x0A, 0x49, 0x44, 0x41, 0x54, 0x78, 0x9C, 0x63, 0x00, 0x01, 0x00, 0x00,
  0x05, 0x00, 0x01, 0x0D, 0x0A, 0x2D, 0xB4, 0x00, 0x00, 0x00, 0x00, 0x49,
  0x45, 0x4E, 0x44, 0xAE, 0x42, 0x60, 0x82,
]);

class _TestAssetBundle extends CachingAssetBundle {
  final Uint8List pngBytes;

  _TestAssetBundle(this.pngBytes);

  @override
  Future<ByteData> load(String key) async {
    if (key == 'AssetManifest.bin') {
      return const StandardMessageCodec().encodeMessage(<Object?, Object?>{})!;
    }
    if (key == 'AssetManifest.json') {
      return ByteData.view(Uint8List.fromList('{} '.codeUnits).buffer);
    }
    if (key == 'images/choreo.png' || key == 'images/field26.png') {
      return ByteData.view(pngBytes.buffer);
    }
    throw FlutterError('Asset not found in test bundle: $key');
  }

  @override
  Future<String> loadString(String key, {bool cache = true}) async {
    if (key == 'AssetManifest.json') return '{}';
    return super.loadString(key, cache: cache);
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late bool opened;
  late bool duplicated;
  late bool deleted;
  String? name;
  late List<List<Translation2d>> samplePaths;

  setUp(() {
    opened = false;
    duplicated = false;
    deleted = false;
    name = null;
    samplePaths = [
      [
        Translation2d(1.0, 2.0),
        Translation2d(3.0, 4.0),
      ],
    ];
  });

  Widget buildCard({
    String? warningMessage,
    bool choreoItem = false,
  }) {
    return DefaultAssetBundle(
      bundle: _TestAssetBundle(_transparentPng),
      child: MaterialApp(
        home: Scaffold(
          body: SizedBox(
            width: 300,
            height: 240,
            child: ProjectItemCard(
              name: 'test',
              fieldImage: FieldImage.defaultField,
              paths: samplePaths,
              onOpened: () => opened = true,
              onDuplicated: () => duplicated = true,
              onDeleted: () => deleted = true,
              onRenamed: (value) => name = value,
              warningMessage: warningMessage,
              choreoItem: choreoItem,
            ),
          ),
        ),
      ),
    );
  }

  testWidgets('hover/open', (widgetTester) async {
    await widgetTester.pumpWidget(buildCard(choreoItem: true));
    await widgetTester.pumpAndSettle();

    final gesture =
        await widgetTester.createGesture(kind: PointerDeviceKind.mouse);
    await gesture.addPointer(location: Offset.zero);
    addTearDown(gesture.removePointer);

    await gesture.moveTo(widgetTester.getCenter(find.byType(ProjectItemCard)));
    await widgetTester.pumpAndSettle();

    await gesture.moveTo(Offset.infinite);
    await widgetTester.pumpAndSettle();

    await widgetTester.tap(find.byType(ProjectItemCard));
    await widgetTester.pumpAndSettle();

    expect(opened, true);
  });

  testWidgets('title', (widgetTester) async {
    await widgetTester.pumpWidget(buildCard());
    await widgetTester.pumpAndSettle();

    final nameField = find.byType(RenamableTitle);

    expect(nameField, findsOneWidget);
    expect(
      find.descendant(of: nameField, matching: find.text('test')),
      findsOneWidget,
    );

    await widgetTester.enterText(nameField, 'renamed');
    await widgetTester.testTextInput.receiveAction(TextInputAction.done);
    await widgetTester.pump();

    expect(name, 'renamed');
  });

  testWidgets('duplicate', (widgetTester) async {
    await widgetTester.pumpWidget(buildCard());
    await widgetTester.pumpAndSettle();

    final popup = find.byType(PopupMenuButton<String>);

    expect(popup, findsOneWidget);

    await widgetTester.tap(popup);
    await widgetTester.pumpAndSettle();

    expect(find.text('Duplicate'), findsOneWidget);

    await widgetTester.tap(find.text('Duplicate'));
    await widgetTester.pumpAndSettle();

    expect(duplicated, true);
  });

  testWidgets('delete cancel', (widgetTester) async {
    await widgetTester.pumpWidget(buildCard());
    await widgetTester.pumpAndSettle();

    final popup = find.byType(PopupMenuButton<String>);

    expect(popup, findsOneWidget);

    await widgetTester.tap(popup);
    await widgetTester.pumpAndSettle();

    expect(find.text('Delete'), findsOneWidget);

    await widgetTester.tap(find.text('Delete'));
    await widgetTester.pumpAndSettle();

    expect(find.byType(AlertDialog), findsOneWidget);
    expect(find.text('CANCEL'), findsOneWidget);

    await widgetTester.tap(find.text('CANCEL'));
    await widgetTester.pumpAndSettle();

    expect(deleted, false);
  });

  testWidgets('delete confirm', (widgetTester) async {
    await widgetTester.pumpWidget(buildCard());
    await widgetTester.pumpAndSettle();

    final popup = find.byType(PopupMenuButton<String>);

    expect(popup, findsOneWidget);

    await widgetTester.tap(popup);
    await widgetTester.pumpAndSettle();

    expect(find.text('Delete'), findsOneWidget);

    await widgetTester.tap(find.text('Delete'));
    await widgetTester.pumpAndSettle();

    expect(find.byType(AlertDialog), findsOneWidget);
    expect(find.text('DELETE'), findsOneWidget);

    await widgetTester.tap(find.text('DELETE'));
    await widgetTester.pumpAndSettle();

    expect(deleted, true);
  });

  testWidgets('shows warning icon', (widgetTester) async {
    await widgetTester.pumpWidget(buildCard(warningMessage: 'test warning'));
    await widgetTester.pumpAndSettle();

    final warningIcon = find.byTooltip('test warning');

    expect(warningIcon, findsOneWidget);
  });
}