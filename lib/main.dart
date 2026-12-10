import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'core/theme/app_theme.dart';
import 'controllers/rider_providers.dart';
import 'features/cockpit/map_cockpit_screen.dart';
import 'features/intake/batch_intake_screen.dart';
import 'features/ledger/ledger_history_screen.dart';
import 'features/settings/settings_screen.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(
    const ProviderScope(
      child: RiderFlowApp(),
    ),
  );
}

class RiderFlowApp extends ConsumerStatefulWidget {
  const RiderFlowApp({
    super.key,
    this.enableDeviceHooks = true,
  });

  final bool enableDeviceHooks;

  @override
  ConsumerState<RiderFlowApp> createState() => _RiderFlowAppState();
}

class _RiderFlowAppState extends ConsumerState<RiderFlowApp> {
  @override
  void initState() {
    super.initState();
    Future.microtask(() {
      ref
          .read(riderControllerProvider.notifier)
          .bootstrap(enableDeviceHooks: widget.enableDeviceHooks);
    });
  }

  @override
  Widget build(BuildContext context) {
    final settings = ref.watch(
      riderControllerProvider.select((s) => s.settings),
    );

    return MaterialApp(
      title: 'RiderFlow ส่งไว',
      debugShowCheckedModeBanner: false,
      themeMode: settings.themeMode,
      theme: AppTheme.light(highContrast: settings.highContrastDaylight),
      darkTheme: AppTheme.dark(oledBlack: true),
      home: RiderHomeShell(enableDeviceHooks: widget.enableDeviceHooks),
    );
  }
}

class RiderHomeShell extends ConsumerStatefulWidget {
  const RiderHomeShell({
    super.key,
    this.enableDeviceHooks = true,
  });

  final bool enableDeviceHooks;

  @override
  ConsumerState<RiderHomeShell> createState() => _RiderHomeShellState();
}

class _RiderHomeShellState extends ConsumerState<RiderHomeShell> {
  int _tab = 0;

  @override
  Widget build(BuildContext context) {
    final activeCount = ref.watch(
      riderControllerProvider.select((s) => s.pendingCount + s.deferredCount),
    );
    final historyCount = ref.watch(
      riderControllerProvider.select((s) => s.history.length),
    );
    final incomingNotice = ref.watch(
      riderControllerProvider.select((s) => s.incomingNotice),
    );

    if (incomingNotice != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(incomingNotice)),
        );
        ref.read(riderControllerProvider.notifier).clearIncomingNotice();
        if (_tab != 0) setState(() => _tab = 0);
      });
    }

    return Scaffold(
      body: IndexedStack(
        index: _tab,
        children: [
          MapCockpitScreen(
            enableMapTiles: widget.enableDeviceHooks,
            onRequestTabSwitch: (idx) => setState(() => _tab = idx),
          ),
          BatchIntakeScreen(
            onDoneSwitchToMap: () => setState(() => _tab = 0),
          ),
          LedgerHistoryScreen(
            onReopenSwitchToMap: () => setState(() => _tab = 0),
          ),
          const SettingsScreen(),
        ],
      ),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _tab,
        onDestinationSelected: (i) => setState(() => _tab = i),
        destinations: [
          NavigationDestination(
            icon: Badge(
              isLabelVisible: activeCount > 0,
              label: Text('$activeCount'),
              child: const Icon(Icons.map_outlined),
            ),
            selectedIcon: Badge(
              isLabelVisible: activeCount > 0,
              label: Text('$activeCount'),
              child: const Icon(Icons.map),
            ),
            label: 'แผนที่ & วิ่งงาน',
          ),
          const NavigationDestination(
            icon: Icon(Icons.playlist_add_outlined),
            selectedIcon: Icon(Icons.playlist_add_check),
            label: 'รับงานชุด',
          ),
          NavigationDestination(
            icon: Badge(
              isLabelVisible: historyCount > 0,
              label: Text('$historyCount'),
              child: const Icon(Icons.account_balance_wallet_outlined),
            ),
            selectedIcon: const Icon(Icons.account_balance_wallet),
            label: 'บัญชี & ประวัติ',
          ),
          const NavigationDestination(
            icon: Icon(Icons.tune_outlined),
            selectedIcon: Icon(Icons.tune),
            label: 'ตั้งค่า',
          ),
        ],
      ),
    );
  }
}
