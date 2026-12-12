class ServiceFilter {
  final String searchQuery;
  final String categoryId;
  final String minRating;
  final String sortBy;
  final bool showAllServices;

  const ServiceFilter({
    this.searchQuery = '',
    this.categoryId = 'all',
    this.minRating = 'any',
    this.sortBy = 'default',
    this.showAllServices = true,
  });

  ServiceFilter copyWith({
    String? searchQuery,
    String? categoryId,
    String? minRating,
    String? sortBy,
    bool? showAllServices,
  }) {
    return ServiceFilter(
      searchQuery: searchQuery ?? this.searchQuery,
      categoryId: categoryId ?? this.categoryId,
      minRating: minRating ?? this.minRating,
      sortBy: sortBy ?? this.sortBy,
      showAllServices: showAllServices ?? this.showAllServices,
    );
  }

  int get activeFilterCount {
    var count = 0;
    if (searchQuery.isNotEmpty) count++;
    if (categoryId != 'all') count++;
    if (minRating != 'any') count++;
    if (sortBy == 'price_low' || sortBy == 'price_high') count++;
    if (!showAllServices) count++;
    return count;
  }
}