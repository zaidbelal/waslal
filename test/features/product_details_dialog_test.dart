import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:wissal/core/models/product_unit.dart';
import 'package:wissal/features/merchant/products/services/products_service.dart';
import 'package:wissal/features/merchant/products/widgets/product_details_sheet.dart';

void main() {
  testWidgets('ProductDetailsSheet manual qty dialog reproduces or passes', (tester) async {
    tester.view.physicalSize = const Size(412, 915);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final product = ProductModel(
      id: 'p1',
      name: 'بيبسي دريم اسود',
      brandId: 'b1',
      price: 2400,
      hasBaseStock: true,
      baseStock: 983,
      itemsPerCarton: 30,
      sizeMl: 250,
      units: const [
        ProductUnit(label: 'كرتون', qty: 30, price: 2400),
        ProductUnit(label: 'نصف كرتون', qty: 15, price: 1200),
      ],
      variants: const [
        ProductVariant(
          id: 'v2',
          label: 'بيبسي دريم اسود كبير',
          price: 3000,
          stock: 100,
          itemsPerCarton: 24,
          units: [ProductUnit(label: 'كرتون', qty: 24, price: 3000)],
        ),
      ],
    );

    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          home: Directionality(
            textDirection: TextDirection.rtl,
            child: Scaffold(
              body: Builder(
                builder: (ctx) => Center(
                  child: ElevatedButton(
                    onPressed: () {
                      showModalBottomSheet<void>(
                        context: ctx,
                        isScrollControlled: true,
                        backgroundColor: Colors.transparent,
                        builder: (_) => ProductDetailsSheet(product: product),
                      );
                    },
                    child: const Text('open'),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();

    // Tap the quantity '1' between + and -
    await tester.tap(find.text('1'));
    await tester.pumpAndSettle();

    // Enter '5' and tap تأكيد
    await tester.enterText(find.byType(TextField), '5');
    await tester.tap(find.text('تأكيد'));
    await tester.pumpAndSettle();

    expect(find.text('5'), findsOneWidget);
  });
}
