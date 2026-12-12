class ProductCategory {
  final String id;
  final String name;
  final String slug;
  final String description;
  final String imageUrl;
  final String? image;
  final int sortOrder;
  final String status;
  final bool isActive;
  final DateTime? createdAt;
  final DateTime? updatedAt;

  ProductCategory({
    required this.id,
    required this.name,
    this.slug = '',
    this.description = '',
    this.imageUrl = '',
    this.image,
    this.sortOrder = 0,
    this.status = 'active',
    this.isActive = true,
    this.createdAt,
    this.updatedAt,
  });

  String get displayImage => imageUrl.isNotEmpty ? imageUrl : (image ?? '');

  factory ProductCategory.fromJson(Map<String, dynamic> json) {
    return ProductCategory(
      id: json['id'] as String,
      name: json['name'] as String? ?? '',
      slug: json['slug'] as String? ?? '',
      description: json['description'] as String? ?? '',
      imageUrl: (json['image_url'] as String?) ?? (json['image'] as String?) ?? '',
      image: json['image'] as String?,
      sortOrder: json['sort_order'] as int? ?? 0,
      status: json['status'] as String? ?? (json['is_active'] == false ? 'inactive' : 'active'),
      isActive: json['is_active'] as bool? ?? (json['status'] == 'inactive' ? false : true),
      createdAt: json['created_at'] != null ? DateTime.tryParse(json['created_at'] as String) : null,
      updatedAt: json['updated_at'] != null ? DateTime.tryParse(json['updated_at'] as String) : null,
    );
  }
}
