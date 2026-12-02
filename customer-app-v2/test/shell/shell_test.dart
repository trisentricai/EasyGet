import 'package:dio/dio.dart';
import 'package:easyget/core/network/api_client.dart';
import 'package:easyget/core/storage/token_store.dart';
import 'package:easyget/features/auth/data/app_user.dart';
import 'package:easyget/features/auth/data/auth_repository.dart';
import 'package:easyget/features/cart/data/cart_repository.dart';
import 'package:easyget/features/catalog/data/catalog_repository.dart';
import 'package:easyget/features/engagement/data/analytics_repository.dart';
import 'package:easyget/features/engagement/data/notifications_repository.dart';
import 'package:easyget/features/engagement/data/order_watcher.dart';
import 'package:easyget/features/search/data/search_repository.dart';
import 'package:easyget/main.dart';
import 'package:easyget/models/cart_models.dart';
import 'package:easyget/models/catalog_models.dart';
import 'package:easyget/models/notification_model.dart';
import 'package:easyget/models/pincode_model.dart';
import 'package:easyget/models/storefront_models.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';

final _user = AppUser(id: 1, email: 'a@b.c', role: 'CUSTOMER');

class _FakeAuthRepo implements AuthRepository {
  _FakeAuthRepo(this.store);
  final TokenStore store;

  @override
  Future<AppUser> me() async => _user;
  @override
  Future<AppUser> login({required String email, required String password}) async => _user;
  @override
  Future<AppUser> loginWithGoogle(String idToken) async => _user;
  @override
  Future<void> register({
    required String email, required String password, required String name,
    String phone = '', String role = 'CUSTOMER',
  }) async {}
  @override
  Future<void> logout() async => store.clear();
  @override
  Future<void> mergeGuestCart() async {}
}

class _FakeCartRepo implements CartRepository {
  _FakeCartRepo(this.totalItems);
  final int totalItems;

  @override
  Future<Cart> fetchCart() async =>
      Cart(id: 1, items: const [], totalItems: totalItems, subtotal: 0);
  @override
  Future<void> addItem({required int variantId, int quantity = 1}) async {}
  @override
  Future<void> updateQty(int itemId, int quantity) async {}
  @override
  Future<void> remove(int itemId) async {}
  @override
  Future<void> clear() async {}
}

class _NoopApiClient extends ApiClient {
  _NoopApiClient() : super(Dio());
  @override
  Future<void> warmUp() async {}
}

/// Empty catalog: the Home tab renders its EmptyState in shell tests.
class _EmptyCatalogRepo implements CatalogRepository {
  @override
  Future<StorefrontRender> platformStorefront() async =>
      const StorefrontRender(
        store: StoreInfo(id: 1, name: 'EasyGet', slug: 'easyget'),
        theme: StoreTheme(),
      );
  @override
  Future<List<Category>> categories() async => const [];
  @override
  Future<CatalogPage> products(
          {String? category,
          String? brand,
          double? minPrice,
          double? maxPrice,
          double? minDiscount,
          bool? isFeatured,
          String? sort,
          int? page}) async =>
      const CatalogPage(results: [], total: 0, page: 1);
  @override
  Future<ProductDetail> product(String slug) => throw UnimplementedError();
  @override
  Future<List<Brand>> brands() => throw UnimplementedError();
  @override
  Future<CatalogPage> search(String query,
          {String? sort,
          int page = 1,
          String? category,
          double? minPrice,
          double? maxPrice,
          bool? isFeatured}) =>
      throw UnimplementedError();
  @override
  Future<PincodeInfo> pincode(String code) => throw UnimplementedError();
  @override
  Future<StorefrontRender> storefront(String slug) =>
      throw UnimplementedError();
}

/// Empty search backend: the standalone search screen renders its hint state.
class _EmptySearchRepo implements SearchRepository {
  @override
  Future<List<String>> suggestions(String query,
          {Object? cancelToken}) async =>
      const [];
  @override
  Future<CatalogPage> results(String query, {int page = 1}) async =>
      const CatalogPage(results: [], total: 0, page: 1);
}

/// The foreground order watcher owns a 60s polling timer that would outlive
/// widget tests (pending-timer invariant). Shell tests suppress it; the
/// watcher lifecycle itself is covered by order_watcher_test.
class _NoopWatcher extends OrderStatusWatcher {
  @override
  void start() {}
}

class _FakeNotificationsRepo implements NotificationsRepository {
  _FakeNotificationsRepo(this.unread);
  final int unread;

  @override
  Future<List<AppNotification>> list() async => const [];
  @override
  Future<int> unreadCount() async => unread;
  @override
  Future<void> markRead(int id) async {}
  @override
  Future<void> markAllRead() async {}
}

class _NoopAnalytics implements AnalyticsRepository {
  @override
  Future<void> track({
    required String eventType,
    Map<String, dynamic> properties = const {},
  }) async {}
  @override
  Future<void> trackBatch(List<AnalyticsEvent> events) async {}
}

Future<ProviderContainer> _pumpApp(
  WidgetTester tester, {
  required bool signedIn,
  int cartItems = 0,
  int unread = 0,
}) async {
  final store = InMemoryTokenStore();
  if (signedIn) await store.save(access: 'A', refresh: 'R');

  final container = ProviderContainer(overrides: [
    tokenStoreProvider.overrideWithValue(store),
    authRepositoryProvider.overrideWithValue(_FakeAuthRepo(store)),
    apiClientProvider.overrideWithValue(_NoopApiClient()),
    analyticsRepositoryProvider.overrideWithValue(_NoopAnalytics()),
    cartRepositoryProvider.overrideWithValue(_FakeCartRepo(cartItems)),
    catalogRepositoryProvider.overrideWithValue(_EmptyCatalogRepo()),
    searchRepositoryProvider.overrideWithValue(_EmptySearchRepo()),
    notificationsRepositoryProvider
        .overrideWithValue(_FakeNotificationsRepo(unread)),
    orderWatcherProvider.overrideWith(() => _NoopWatcher()),
  ]);
  addTearDown(container.dispose);

  await tester.pumpWidget(
    UncontrolledProviderScope(container: container, child: const EasyGetApp()),
  );
  await tester.pumpAndSettle();
  return container;
}

void main() {
  setUpAll(() {
    GoogleFonts.config.allowRuntimeFetching = false;
  });

  testWidgets('guest (no session) lands on /home with the 3-tab BottomNav',
      (tester) async {
    await _pumpApp(tester, signedIn: false);
    expect(find.text('Nothing here yet'), findsOneWidget);
    expect(find.text('Home'), findsOneWidget);
    expect(find.text('Category'), findsOneWidget);
    expect(find.text('Cart'), findsOneWidget);
    expect(find.text('Search'), findsNothing);
    expect(find.text('Orders'), findsNothing);
  });

  testWidgets('signed-in lands on /home with the 3-tab BottomNav',
      (tester) async {
    await _pumpApp(tester, signedIn: true);

    expect(find.text('Nothing here yet'), findsOneWidget);
    expect(find.text('Home'), findsOneWidget);
    expect(find.text('Category'), findsOneWidget);
    expect(find.text('Cart'), findsOneWidget);
    expect(find.text('Browse'), findsNothing);
    expect(find.text('Search'), findsNothing);
    expect(find.text('Orders'), findsNothing);
  });

  testWidgets('home AppBar shows the address row + ETA pill slots',
      (tester) async {
    await _pumpApp(tester, signedIn: true);

    expect(find.byKey(const Key('home-address-row')), findsOneWidget);
    expect(find.byKey(const Key('home-eta-pill')), findsOneWidget);
    expect(find.byKey(const Key('app-search-bar')), findsOneWidget);
  });

  testWidgets('cart badge is hidden at 0 and shown when items exist',
      (tester) async {
    await _pumpApp(tester, signedIn: true, cartItems: 0);
    expect(find.byKey(const Key('cart-badge')), findsNothing);

    await _pumpApp(tester, signedIn: true, cartItems: 3);
    expect(find.byKey(const Key('cart-badge')), findsOneWidget);
    expect(find.text('3'), findsOneWidget);
  });

  testWidgets('tapping Category switches branch and shows all categories',
      (tester) async {
    await _pumpApp(tester, signedIn: true);

    await tester.tap(find.text('Category'));
    await tester.pumpAndSettle();

    expect(find.text('No categories yet'), findsOneWidget);
    expect(find.text('Nothing here yet'), findsNothing);

    await tester.tap(find.text('Home'));
    await tester.pumpAndSettle();
    expect(find.text('Nothing here yet'), findsOneWidget);
  });

  testWidgets('tapping the SearchBar opens the standalone /search screen',
      (tester) async {
    await _pumpApp(tester, signedIn: true);

    await tester.tap(find.byKey(const Key('app-search-bar')));
    await tester.pumpAndSettle();

    expect(find.text('Search the store'), findsOneWidget);
  });

  testWidgets('bell badge hides at 0 and shows the unread count',
      (tester) async {
    await _pumpApp(tester, signedIn: true, unread: 0);
    expect(find.byKey(const Key('home-notifications')), findsOneWidget);
    expect(find.byKey(const Key('notif-badge')), findsNothing);

    await _pumpApp(tester, signedIn: true, unread: 3);
    expect(find.byKey(const Key('notif-badge')), findsOneWidget);
    expect(find.text('3'), findsOneWidget);
  });
}