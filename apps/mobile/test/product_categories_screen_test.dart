import 'package:beloli/features/products/screens/products_screen.dart';
import 'package:beloli/shared/models/models.dart';
import 'package:beloli/shared/models/product_category.dart';
import 'package:beloli/shared/providers/providers.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('category parsing uses the fallback image field', () {
    final category = ProductCategory.fromJson({
      'id': 'category-1',
      'name': 'Skincare',
      'image_url': '',
      'image': 'https://example.com/category.jpg',
      'sort_order': 2,
      'status': 'active',
      'is_active': true,
    });

    expect(category.displayImage, 'https://example.com/category.jpg');
    expect(category.isActive, isTrue);
    expect(category.sortOrder, 2);
  });

  testWidgets('categories can be selected and cleared', (tester) async {
    final category = ProductCategory(id: 'category-1', name: 'Skincare');
    final container = ProviderContainer(
      overrides: [
        productCategoriesProvider.overrideWith((ref) async => [category]),
        productsProvider(
          '',
        ).overrideWith((ref) async => [_product(categoryId: category.id)]),
      ],
    );
    addTearDown(container.dispose);

    await tester.pumpWidget(
      ScreenUtilInit(
        designSize: const Size(375, 812),
        builder: (context, child) => UncontrolledProviderScope(
          container: container,
          child: const MaterialApp(home: ProductsScreen()),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Skincare'), findsOneWidget);
    expect(find.text('1 product'), findsOneWidget);
    expect(find.byIcon(Icons.category_outlined), findsWidgets);
    final categoryGrid = tester.widget<GridView>(find.byType(GridView));
    expect(
      (categoryGrid.gridDelegate as SliverGridDelegateWithFixedCrossAxisCount)
          .crossAxisCount,
      2,
    );

    await tester.ensureVisible(find.text('Skincare'));
    await tester.tap(find.text('Skincare'));
    await tester.pump();
    expect(container.read(selectedProductCategoryIdProvider), category.id);

    await tester.ensureVisible(find.text('All Categories'));
    await tester.tap(find.text('All Categories'));
    await tester.pump();
    expect(container.read(selectedProductCategoryIdProvider), isNull);
  });

  testWidgets('shows the empty state and zero product count', (tester) async {
    final container = ProviderContainer(
      overrides: [
        productCategoriesProvider.overrideWith((ref) async => const []),
        productsProvider('').overrideWith((ref) async => const []),
      ],
    );
    addTearDown(container.dispose);

    await tester.pumpWidget(
      ScreenUtilInit(
        designSize: const Size(375, 812),
        builder: (context, child) => UncontrolledProviderScope(
          container: container,
          child: const MaterialApp(home: ProductsScreen()),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('0 products'), findsOneWidget);
    expect(find.text('All Categories'), findsOneWidget);
    expect(find.text('No categories available'), findsOneWidget);

    await tester.drag(find.byType(CustomScrollView), const Offset(0, -600));
    await tester.pumpAndSettle();
    expect(find.text('No products found'), findsOneWidget);
  });
}

Product _product({String? categoryId}) {
  return Product(
    id: 'product-1',
    name: 'Test Product',
    categoryId: categoryId,
    price: 100,
    stockQuantity: 1,
  );
}
