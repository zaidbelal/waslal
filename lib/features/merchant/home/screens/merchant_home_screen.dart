import 'package:wissal/features/merchant/store/shop.dart' show shopProvider, ShopHome, ZazaButton;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../../core/constants/app_colors.dart';
import '../../../../core/constants/app_adaptive_colors.dart';
import '../../cart/widgets/cart_floating_button.dart';
import 'tabs/home_tab.dart';
import 'tabs/history_tab.dart';
import 'tabs/orders_tab.dart';
import 'tabs/profile_tab.dart';

final _activeTabProvider = StateProvider.autoDispose<int>((ref) => 0);

class MerchantHomeScreen extends ConsumerStatefulWidget {
  const MerchantHomeScreen({super.key});

  @override
  ConsumerState<MerchantHomeScreen> createState() => _MerchantHomeScreenState();
}

class _MerchantHomeScreenState extends ConsumerState<MerchantHomeScreen> {
  void _history() {
    Navigator.of(context).push(MaterialPageRoute(builder: (_) => const HistoryTab()));
  }

  @override
  Widget build(BuildContext context) {
    ref.watch(shopProvider.select((shop) => shop.uid));
    final activeTab = ref.watch(_activeTabProvider);

    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle(
        statusBarColor: Colors.transparent,
        systemNavigationBarColor: Colors.transparent,
        statusBarIconBrightness:
            context.isDark ? Brightness.light : Brightness.dark,
        systemNavigationBarIconBrightness:
            context.isDark ? Brightness.light : Brightness.dark,
      ),
      child: Scaffold(
        backgroundColor: context.bgPage,
        body: Stack(
          children: [
            IndexedStack(
              index: activeTab,
              children: [
                const HomeTab(),
                ShopHome(onHistory: _history),
                OrdersTab(onNavigateToHistory: _history),
                const ProfileTab(),
              ],
            ),
            if (activeTab == 0) const Positioned(
              bottom: 0,
              left: 0,
              right: 0,
              child: CartFloatingButton(),
            ),
          ],
        ),
        bottomNavigationBar: Container(
          decoration: BoxDecoration(
            color: context.bgHeader,
            boxShadow: context.isDark ? null : [
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.07),
                blurRadius: 20,
                offset: const Offset(0, -4),
              ),
            ],
          ),
          child: SafeArea(
            child: SizedBox(
              height: 68,
              child: Row(
                children: [
                  _NavItem(
                    icon: Icons.shopping_bag_rounded,
                    iconOutlined: Icons.shopping_bag_outlined,
                    label: 'تسوّق',
                    index: 0,
                    activeTab: activeTab,
                    onTap: () =>
                        ref.read(_activeTabProvider.notifier).state = 0,
                  ),
                  _NavItem(
                    icon: Icons.storefront_rounded,
                    iconOutlined: Icons.storefront_outlined,
                    label: 'متجري',
                    index: 1,
                    activeTab: activeTab,
                    onTap: () =>
                        ref.read(_activeTabProvider.notifier).state = 1,
                  ),
                  ZazaButton(onSection: (tab) {
                    if (!mounted) return;
                    if (tab == 4) {
                      _history();
                    } else {
                      ref.read(_activeTabProvider.notifier).state = tab;
                    }
                  }),
                  _NavItem(
                    icon: Icons.receipt_long_rounded,
                    iconOutlined: Icons.receipt_long_outlined,
                    label: 'طلباتي',
                    index: 2,
                    activeTab: activeTab,
                    onTap: () =>
                        ref.read(_activeTabProvider.notifier).state = 2,
                  ),
                  _NavItem(
                    icon: Icons.person_rounded,
                    iconOutlined: Icons.person_outline_rounded,
                    label: 'حسابي',
                    index: 3,
                    activeTab: activeTab,
                    onTap: () =>
                        ref.read(_activeTabProvider.notifier).state = 3,
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

// ══════════════════════════════════════════
// عنصر التنقل
// ══════════════════════════════════════════
class _NavItem extends StatelessWidget {
  final IconData icon;
  final IconData iconOutlined;
  final String label;
  final int index;
  final int activeTab;
  final VoidCallback onTap;

  const _NavItem({
    required this.icon,
    required this.iconOutlined,
    required this.label,
    required this.index,
    required this.activeTab,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final isActive = index == activeTab;

    return Expanded(
      child: GestureDetector(
        onTap: () {
          HapticFeedback.lightImpact();
          onTap();
        },
        behavior: HitTestBehavior.opaque,
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            AnimatedContainer(
              duration: const Duration(milliseconds: 250),
              curve: Curves.easeOutCubic,
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
              decoration: BoxDecoration(
                color: isActive
                    ? AppColors.primary.withValues(alpha: 0.12)
                    : Colors.transparent,
                borderRadius: BorderRadius.circular(20),
              ),
              child: Icon(
                isActive ? icon : iconOutlined,
                size: 24,
                color: isActive ? AppColors.primary : const Color(0xFFAAAAAA),
              ),
            ),
            const SizedBox(height: 2),
            AnimatedDefaultTextStyle(
              duration: const Duration(milliseconds: 250),
              style: TextStyle(
                fontSize: 11,
                fontFamily: 'Cairo',
                fontWeight: isActive ? FontWeight.w700 : FontWeight.w500,
                color: isActive ? AppColors.primary : const Color(0xFFAAAAAA),
              ),
              child: FittedBox(fit: BoxFit.scaleDown, child: Text(label)),
            ),
          ],
        ),
      ),
    );
  }
}
