class BillingInfo {
  final int? id;
  final String address;
  final String apartment;
  final String city;
  final String country;
  final String zipcode;

  const BillingInfo({
    this.id,
    required this.address,
    required this.apartment,
    required this.city,
    required this.country,
    required this.zipcode,
  });

  factory BillingInfo.empty() => const BillingInfo(
        address: '',
        apartment: '',
        city: '',
        country: '',
        zipcode: '',
      );

  factory BillingInfo.fromJson(Map<String, dynamic> json) => BillingInfo(
        id: json['id'] as int?,
        address: (json['address'] as String?) ?? '',
        apartment: (json['apartment'] as String?) ?? '',
        city: (json['city'] as String?) ?? '',
        country: (json['country'] as String?) ?? '',
        zipcode: (json['zipcode'] as String?) ?? '',
      );

  Map<String, dynamic> toJson() => {
        'address': address,
        'apartment': apartment,
        'city': city,
        'country': country,
        'zipcode': zipcode,
      };

  bool get isEmpty => address.isEmpty && city.isEmpty;
}
