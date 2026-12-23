import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../core/content/legal_content.dart';
import '../features/auth/presentation/auth_view_model.dart';

import '../features/auth/presentation/onboarding_screen.dart';
import '../features/auth/presentation/phone_auth_screen.dart';
import '../features/auth/presentation/splash_screen.dart';
import '../features/auth/presentation/welcome_screen.dart';
import '../features/bookings/presentation/bookings_screen.dart';
import '../features/bookings/presentation/order_detail_screen.dart';
import '../features/bookings/presentation/receipt_screen.dart';
import '../features/centres/presentation/booking/centre_booking_screen.dart';
import '../features/centres/presentation/centre_detail/centre_detail_screen.dart';
import '../features/centres/presentation/centres_list/centres_list_screen.dart';
import '../features/checkout/presentation/checkout_screen.dart';
import '../features/equipment/presentation/equipment_screen.dart';
import '../features/home/presentation/home_screen.dart';
import '../features/medicines/presentation/medicine_cart_screen.dart';
import '../features/medicines/presentation/medicines_screen.dart';
import '../features/medicines/presentation/medicines_coming_soon_screen.dart';
import '../features/centres/presentation/centres_coming_soon_screen.dart';
import '../core/config/app_features.dart';
import '../features/notifications/presentation/notifications_screen.dart';
import '../features/nurses/presentation/nurse_detail/nurse_detail_screen.dart';
import '../features/nurses/presentation/nurses_list/nurses_list_screen.dart';
import '../features/nurses/presentation/quick_booking/nurse_quick_booking_screen.dart';
import '../features/profile/presentation/delete_account_screen.dart';
import '../features/profile/presentation/faq_screen.dart';
import '../features/profile/presentation/legal_screen.dart';
import '../features/profile/presentation/profile_screen.dart';
import '../features/services/presentation/category_services_screen.dart';
import '../features/services/presentation/service_detail_screen.dart';

/// Services that open another page instead of their detail page.
const serviceRedirects = <String, String>{
  'physiotherapist-doctor-visit': '/category-services/physiotherapy',
};

final GoRouter appRouter = GoRouter(
  initialLocation: '/splash',
  routes: [
    GoRoute(
      path: '/splash',
      builder: (context, state) => const SplashScreen(),
    ),
    GoRoute(
      path: '/welcome',
      builder: (context, state) => WelcomeScreen(
        onGetStarted: () => context.push('/auth/phone'),
        onExploreGuest: () => context.go('/'),
      ),
    ),
    GoRoute(
      path: '/auth/phone',
      builder: (context, state) => PhoneAuthScreen(
        onBack: () {
          if (context.canPop()) {
            context.pop();
          } else {
            context.go('/welcome');
          }
        },
        // Returning users with a complete profile skip the setup screen
        // (web LoginForm: profile step only when status is 'authenticated').
        onAuthenticated: () {
          final status = ProviderScope.containerOf(context, listen: false).read(authViewModelProvider).status;
          context.go(status == AuthStatus.onboarded ? '/' : '/onboarding');
        },
      ),
    ),
    GoRoute(
      path: '/onboarding',
      builder: (context, state) => OnboardingScreen(
        onCompleted: () => context.go('/'),
      ),
    ),
    GoRoute(
      path: '/',
      builder: (context, state) => const HomeScreen(),
    ),
    GoRoute(
      path: '/category-services/:category',
      builder: (context, state) => CategoryServicesScreen(
        category: state.pathParameters['category'] ?? 'nursing',
      ),
    ),
    GoRoute(
      path: '/nurse-services',
      builder: (context, state) => const CategoryServicesScreen(
        category: 'nursing',
      ),
    ),
    GoRoute(
      path: '/services/:serviceId',
      // Some services open another page instead of their own detail page
      // (same as the website's serviceHref): Physiotherapist → Physiotherapy list.
      redirect: (context, state) => serviceRedirects[state.pathParameters['serviceId']],
      builder: (context, state) => ServiceDetailScreen(
        serviceId: state.pathParameters['serviceId'] ?? 'quick-care',
      ),
    ),
    GoRoute(
      path: '/nurses',
      builder: (context, state) => NursesListScreen(
        initialService: state.uri.queryParameters['service'],
      ),
    ),
    GoRoute(
      path: '/nurse-quick-booking',
      builder: (context, state) => NurseQuickBookingScreen(
        serviceId: state.uri.queryParameters['service'],
        nurseId: state.uri.queryParameters['nurse'],
        optionId: state.uri.queryParameters['option'],
        slot: state.uri.queryParameters['slot'],
        subId: state.uri.queryParameters['sub'],
      ),
    ),
    GoRoute(
      path: '/nurses/:nurseId',
      builder: (context, state) => NurseDetailScreen(
        nurseId: state.pathParameters['nurseId']!,
      ),
    ),
    GoRoute(
      path: '/centres',
      builder: (context, state) =>
          AppFeatures.centres ? const CentresListScreen() : const CentresComingSoonScreen(),
    ),
    GoRoute(
      path: '/centre-booking/:centreId',
      builder: (context, state) => AppFeatures.centres
          ? CentreBookingScreen(centreId: state.pathParameters['centreId']!)
          : const CentresComingSoonScreen(),
    ),
    GoRoute(
      path: '/centres/:centreId',
      builder: (context, state) => AppFeatures.centres
          ? CentreDetailScreen(centreId: state.pathParameters['centreId']!)
          : const CentresComingSoonScreen(),
    ),
    GoRoute(
      path: '/equipment',
      builder: (context, state) => const EquipmentScreen(),
    ),
    GoRoute(
      path: '/medicines',
      builder: (context, state) => AppFeatures.medicines
          ? MedicinesScreen(openUpload: state.uri.queryParameters['upload'] == '1')
          : const MedicinesComingSoonScreen(),
    ),
    GoRoute(
      path: '/medicines/cart',
      builder: (context, state) =>
          AppFeatures.medicines ? const MedicineCartScreen() : const MedicinesComingSoonScreen(),
    ),
    GoRoute(
      path: '/bookings',
      builder: (context, state) => const BookingsScreen(),
    ),
    // One booking (orders.id): visit tracker, or order status for the rest.
    GoRoute(
      path: '/bookings/:id',
      builder: (context, state) => OrderDetailScreen(
        orderId: state.pathParameters['id']!,
      ),
    ),
    // Payment receipt for a paid booking (view + download PDF).
    GoRoute(
      path: '/bookings/:id/receipt',
      builder: (context, state) => ReceiptScreen(
        orderId: state.pathParameters['id']!,
      ),
    ),
    GoRoute(
      path: '/checkout',
      builder: (context, state) => CheckoutScreen(
        equipmentId: state.uri.queryParameters['equipment'],
      ),
    ),
    GoRoute(
      path: '/notifications',
      builder: (context, state) => const NotificationsScreen(),
    ),
    GoRoute(
      path: '/profile',
      builder: (context, state) => const ProfileScreen(),
    ),
    GoRoute(
      path: '/faq',
      builder: (context, state) => const FaqScreen(),
    ),
    // Same paths as the website.
    GoRoute(
      path: '/privacy',
      builder: (context, state) => const LegalScreen(doc: privacyPolicy),
    ),
    GoRoute(
      path: '/terms',
      builder: (context, state) => const LegalScreen(doc: termsAndConditions),
    ),
    GoRoute(
      path: '/delete-account',
      builder: (context, state) => const DeleteAccountScreen(),
    ),
  ],
);
