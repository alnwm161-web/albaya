import 'package:flutter_test/flutter_test.dart';
import 'package:souq_albayaa/models/product.dart';

void main() {
  test('seller phone is only exposed when the seller opted in', () {
    final hidden = Product.fromMap(_productRow(phonePublic: false));
    final visible = Product.fromMap(_productRow(phonePublic: true));

    expect(hidden.sellerPhone, isNull);
    expect(visible.sellerPhone, '+9647700000000');
  });

  test('relative listing time uses the created timestamp', () {
    final now = DateTime.utc(2026, 12, 5, 12);

    expect(
      formatTimeAgo(now.subtract(const Duration(hours: 2)), now: now),
      'قبل 2 ساعة',
    );
    expect(
      formatTimeAgo(now.subtract(const Duration(minutes: 8)), now: now),
      'قبل 8 دقيقة',
    );
  });
}

Map<String, dynamic> _productRow({required bool phonePublic}) => {
  'id': '00000000-0000-4000-8000-000000000001',
  'title': 'جهاز تجريبي',
  'description': 'وصف',
  'price': 100000,
  'condition': 'used',
  'status': 'active',
  'is_negotiable': false,
  'governorate': 'بغداد',
  'district': 'الكرادة',
  'images': <String>[],
  'created_at': '2026-12-05T12:00:00Z',
  'categories': {'name_ar': 'إلكترونيات وهواتف'},
  'profiles': {
    'full_name': 'بائع',
    'phone': '+9647700000000',
    'phone_public': phonePublic,
  },
};
