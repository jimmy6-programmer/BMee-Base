double calculateServiceLocationSurcharge({
  required String serviceLocation,
  required double basePrice,
}) {
  return serviceLocation == 'outdoor' ? basePrice * 0.25 : 0.0;
}
