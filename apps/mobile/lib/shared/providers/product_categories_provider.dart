import "package:flutter_riverpod/flutter_riverpod.dart";
import "package:flutter_riverpod/legacy.dart";
import "package:beloli/services/product_service.dart";
import "package:beloli/shared/models/product_category.dart";

final productCategoriesProvider =
    FutureProvider.autoDispose<List<ProductCategory>>((ref) async {
      return ProductService().getProductCategories();
    });

final selectedProductCategoryIdProvider = StateProvider<String?>((ref) => null);
