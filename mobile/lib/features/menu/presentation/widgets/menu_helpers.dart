import 'dart:convert';
import 'dart:typed_data';
import 'package:flutter/material.dart';
import '../../models/menu_item_model.dart';

/// Exact web `DIETARY_TAG_OPTIONS` from `AddMenuItemForm.tsx`.
const List<({String id, String label})> kDietaryTagOptions = [
  (id: 'spicy', label: '🌶️ Spicy'),
  (id: 'jain', label: '🪷 Jain'),
  (id: 'gluten_free', label: '🌾 Gluten-Free'),
  (id: 'bestseller', label: '🔥 Bestseller'),
  (id: 'chef_special', label: '👨‍🍳 Chef Special'),
];

/// Exact web `MENU_TYPE_OPTIONS` from `AddMenuItemForm.tsx`.
const List<({String value, String label})> kMenuTypeOptions = [
  (value: 'all_day', label: 'All-Day Dining'),
  (value: 'room_service', label: 'Room Service'),
  (value: 'bar', label: 'Bar & Drinks'),
  (value: 'banquet', label: 'Banquet / Events'),
];

/// Mirror of web `getCategoryEmoji` from `CategoryBar.tsx`.
String getCategoryEmoji(String category) {
  final cat = category.toLowerCase();
  if (cat.contains('noodle') ||
      cat.contains('maggie') ||
      cat.contains('chowmein') ||
      cat.contains('pasta')) {
    return '🍜';
  }
  if (cat.contains('pizza')) return '🍕';
  if (cat.contains('burger')) return '🍔';
  if (cat.contains('sandwich') ||
      cat.contains('garlic bread') ||
      cat.contains('bread') ||
      cat.contains('toast')) {
    return '🥪';
  }
  if (cat.contains('momo') ||
      cat.contains('starter') ||
      cat.contains('appetizer') ||
      cat.contains('manchurian') ||
      cat.contains('roll') ||
      cat.contains('spring roll') ||
      cat.contains('samosa') ||
      cat.contains('cutlet')) {
    return '🥟';
  }
  if (cat.contains('rice') ||
      cat.contains('biryani') ||
      cat.contains('pulao') ||
      cat.contains('thali') ||
      cat.contains('bhel')) {
    return '🍛';
  }
  if (cat.contains('soup')) return '🍲';
  if (cat.contains('coffee') ||
      cat.contains('tea') ||
      cat.contains('hot beverage')) {
    return '☕';
  }
  if (cat.contains('shake') ||
      cat.contains('mocktail') ||
      cat.contains('drink') ||
      cat.contains('beverage') ||
      cat.contains('water') ||
      cat.contains('bottle') ||
      cat.contains('lassi') ||
      cat.contains('cold')) {
    return '🥤';
  }
  if (cat.contains('dessert') ||
      cat.contains('ice cream') ||
      cat.contains('cake') ||
      cat.contains('sweet') ||
      cat.contains('halwa') ||
      cat.contains('falooda') ||
      cat.contains('brownie') ||
      cat.contains('jamun')) {
    return '🍨';
  }
  if (cat.contains('nachos') ||
      cat.contains('fries') ||
      cat.contains('snack') ||
      cat.contains('hot dog')) {
    return '🍟';
  }
  if (cat.contains('parcel')) return '📦';
  return '🍽️';
}

/// Soft pastel gradient matching web `getCategoryGradient`.
LinearGradient getCategoryPastelGradient(String category, bool? isVeg) {
  final cat = category.toLowerCase();
  if (cat.contains('noodle') || cat.contains('chinese')) {
    return const LinearGradient(
      colors: [Color(0xFFFEF3C7), Color(0xFFFFEDD5), Color(0xFFFEE2E2)],
      begin: Alignment.topLeft,
      end: Alignment.bottomRight,
    );
  }
  if (cat.contains('momo') ||
      cat.contains('starter') ||
      cat.contains('appetizer')) {
    return const LinearGradient(
      colors: [Color(0xFFD1FAE5), Color(0xFFCCFBF1), Color(0xFFCFFAFE)],
      begin: Alignment.topLeft,
      end: Alignment.bottomRight,
    );
  }
  if (cat.contains('pizza') ||
      cat.contains('burger') ||
      cat.contains('sandwich')) {
    return const LinearGradient(
      colors: [Color(0xFFFFEDD5), Color(0xFFFFE4E6), Color(0xFFFEE2E2)],
      begin: Alignment.topLeft,
      end: Alignment.bottomRight,
    );
  }
  if (cat.contains('coffee') ||
      cat.contains('beverage') ||
      cat.contains('shake') ||
      cat.contains('mocktail') ||
      cat.contains('water')) {
    return const LinearGradient(
      colors: [Color(0xFFCFFAFE), Color(0xFFDBEAFE), Color(0xFFE0E7FF)],
      begin: Alignment.topLeft,
      end: Alignment.bottomRight,
    );
  }
  if (cat.contains('dessert') ||
      cat.contains('ice cream') ||
      cat.contains('sweet')) {
    return const LinearGradient(
      colors: [Color(0xFFFCE7F3), Color(0xFFF3E8FF), Color(0xFFFFE4E6)],
      begin: Alignment.topLeft,
      end: Alignment.bottomRight,
    );
  }
  if (isVeg == false) {
    return const LinearGradient(
      colors: [Color(0xFFFFE4E6), Color(0xFFFEE2E2), Color(0xFFFFEDD5)],
      begin: Alignment.topLeft,
      end: Alignment.bottomRight,
    );
  }
  return const LinearGradient(
    colors: [Color(0xFFD1FAE5), Color(0xFFCCFBF1), Color(0xFFDCFCE7)],
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
  );
}

/// Indian restaurant Veg / Non-Veg square indicator badge.
class VegIndicator extends StatelessWidget {
  final bool? isVeg;
  final double size;

  const VegIndicator({super.key, required this.isVeg, this.size = 14});

  @override
  Widget build(BuildContext context) {
    if (isVeg == null) return const SizedBox.shrink();
    final color =
        isVeg! ? const Color(0xFF059669) : const Color(0xFFE11D48);
    return Container(
      width: size,
      height: size,
      padding: EdgeInsets.all(size * 0.14),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.96),
        border: Border.all(color: color, width: 1.5),
        borderRadius: BorderRadius.circular(3.5),
      ),
      alignment: Alignment.center,
      child: Container(
        decoration: BoxDecoration(color: color, shape: BoxShape.circle),
      ),
    );
  }
}

/// Food thumbnail with custom photo (network or base64 data URI) + pastel emoji fallback.
class MenuFoodThumbnail extends StatelessWidget {
  final MenuItem item;
  final bool isGrid;

  const MenuFoodThumbnail({
    super.key,
    required this.item,
    this.isGrid = false,
  });

  bool get _hasRealImage {
    final url = item.imageUrl?.trim() ?? '';
    return url.isNotEmpty &&
        url != '/placeholder.svg' &&
        !url.contains('placeholder');
  }

  Widget _emojiFallback() {
    return Container(
      decoration: BoxDecoration(
        gradient: getCategoryPastelGradient(item.category, item.isVeg),
      ),
      alignment: Alignment.center,
      child: Text(
        getCategoryEmoji(
          item.category.isNotEmpty ? item.category : item.name,
        ),
        style: TextStyle(fontSize: isGrid ? 36 : 24),
      ),
    );
  }

  static const int _maxCacheEntries = 60;
  static const int _maxCacheBytes = 4 * 1024 * 1024;
  static final Map<String, Uint8List> _base64Cache = {};
  static int _cachedBytesTotal = 0;

  static Uint8List? _decodeDataUriCached(String url) {
    final existing = _base64Cache[url];
    if (existing != null) return existing;
    final comma = url.indexOf(',');
    if (comma <= 0) return null;
    try {
      final bytes = base64Decode(url.substring(comma + 1));
      if (bytes.length <= _maxCacheBytes) {
        while (_base64Cache.isNotEmpty &&
            (_base64Cache.length >= _maxCacheEntries ||
                _cachedBytesTotal + bytes.length > _maxCacheBytes)) {
          final oldestKey = _base64Cache.keys.first;
          _cachedBytesTotal -= _base64Cache.remove(oldestKey)!.length;
        }
        _base64Cache[url] = bytes;
        _cachedBytesTotal += bytes.length;
      }
      return bytes;
    } catch (_) {
      return null;
    }
  }

  Widget _buildImage() {
    final url = item.imageUrl!.trim();
    if (url.startsWith('data:image')) {
      final bytes = _decodeDataUriCached(url);
      if (bytes != null) {
        return Image.memory(
          bytes,
          fit: BoxFit.cover,
          cacheWidth: 256,
          width: double.infinity,
          height: double.infinity,
          errorBuilder: (_, _, _) => _emojiFallback(),
        );
      }
      return _emojiFallback();
    }
    return Image.network(
      url,
      fit: BoxFit.cover,
      cacheWidth: 256,
      width: double.infinity,
      height: double.infinity,
      errorBuilder: (_, _, _) => _emojiFallback(),
    );
  }

  @override
  Widget build(BuildContext context) {
    final content = Stack(
      fit: StackFit.expand,
      children: [
        _hasRealImage ? _buildImage() : _emojiFallback(),
        if (item.isVeg != null)
          Positioned(
            top: 6,
            left: 6,
            child: VegIndicator(isVeg: item.isVeg),
          ),
        if (item.isSpecial)
          Positioned(
            bottom: 5,
            right: isGrid ? null : 5,
            left: isGrid ? 6 : null,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1.5),
              decoration: BoxDecoration(
                gradient: const LinearGradient(
                  colors: [Color(0xFF9333EA), Color(0xFFDB2777)],
                ),
                borderRadius: BorderRadius.circular(5),
              ),
              child: const Text(
                '★',
                style: TextStyle(
                  fontSize: 9,
                  fontWeight: FontWeight.w800,
                  color: Colors.white,
                ),
              ),
            ),
          ),
      ],
    );

    final clipped = ClipRRect(
      borderRadius: isGrid
          ? const BorderRadius.vertical(top: Radius.circular(15))
          : BorderRadius.circular(14),
      child: SizedBox(
        width: isGrid ? double.infinity : 62,
        height: isGrid ? 108 : 62,
        child: content,
      ),
    );

    if (item.isAvailable) return clipped;
    return ColorFiltered(
      colorFilter: const ColorFilter.matrix(<double>[
        0.2126, 0.7152, 0.0722, 0, 0,
        0.2126, 0.7152, 0.0722, 0, 0,
        0.2126, 0.7152, 0.0722, 0, 0,
        0, 0, 0, 0.75, 0,
      ]),
      child: clipped,
    );
  }
}
