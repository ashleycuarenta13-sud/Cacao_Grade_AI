import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:cacao/services/api_service.dart';
import 'package:cacao/providers/state.dart';
import 'package:cacao/theme.dart';

class NavItem {
  final IconData icon;
  final String label;

  const NavItem(this.icon, this.label);
}

/// Navigation callback shared by all dashboard portals.
///
/// The optional [tab] lets a page request a specific section on the target
/// page (the admin Overview opens User Management on its System Activity tab)
/// without adding a new navigation item.
typedef DashboardNavigate = void Function(int index, {int? tab});

// Shared sidebar and topbar layout for dashboard portals.
class DashboardShell extends ConsumerStatefulWidget {
  final String brandSubtitle;
  final String sectionLabel;
  final String breadcrumb;
  final String footerText;
  final List<NavItem> items;
  final List<String> titles;

  /// Optional one-line context shown under each portal's page title.
  /// Portals that do not supply it keep the original header text.
  final List<String>? pageDescriptions;

  final IconData userIcon;
  final String userName;
  final String userRole;

  final Widget Function(BuildContext context, int index, DashboardNavigate goTo)
  pageBuilder;

  /// Explicit admin presentation flag. Navigation labels are user-facing copy
  /// and must not be used as a role probe.
  final bool adminMode;

  /// Optional hook invoked whenever the shell changes page.
  final void Function(int index, {int? tab})? onNavigate;

  const DashboardShell({
    super.key,
    required this.brandSubtitle,
    required this.sectionLabel,
    required this.breadcrumb,
    required this.footerText,
    required this.items,
    required this.titles,
    this.pageDescriptions,
    required this.userIcon,
    required this.userName,
    required this.userRole,
    required this.pageBuilder,
    this.adminMode = false,
    this.onNavigate,
  });

  @override
  ConsumerState<DashboardShell> createState() => _DashboardShellState();
}

class _DashboardShellState extends ConsumerState<DashboardShell> {
  int _index = 0;

  final _scaffoldKey = GlobalKey<ScaffoldState>();

  void _goTo(int i, {int? tab}) {
    if (i < 0 || i >= widget.items.length) return;

    setState(() {
      _index = i;
    });

    widget.onNavigate?.call(i, tab: tab);

    if (_scaffoldKey.currentState?.isDrawerOpen ?? false) {
      Navigator.of(context).pop();
    }
  }

  Future<void> _signOut() async {
    await ref.read(authProvider.notifier).signOut(clearServerSession: true);

    if (!mounted) return;

    Navigator.of(context).popUntil((route) => route.isFirst);
  }

  Widget _appearanceButton(Pal p) {
    final currentMode = ref.watch(themeProvider);
    final selectedAccent = widget.adminMode && p.dark
        ? AppColors.gold
        : AppColors.violet;

    return PopupMenuButton<ThemeMode>(
      tooltip: 'Appearance Settings',
      initialValue: currentMode,
      icon: Icon(Icons.palette_outlined, color: p.text),
      onSelected: (mode) {
        ref.read(themeProvider.notifier).setTheme(mode);
      },
      itemBuilder: (context) => [
        _appearanceItem(
          ThemeMode.light,
          'Light Mode',
          Icons.light_mode_outlined,
          currentMode,
          selectedAccent,
        ),
        _appearanceItem(
          ThemeMode.dark,
          'Dark Mode',
          Icons.dark_mode_outlined,
          currentMode,
          selectedAccent,
        ),
        _appearanceItem(
          ThemeMode.system,
          'System Default',
          Icons.settings_suggest_outlined,
          currentMode,
          selectedAccent,
        ),
      ],
    );
  }

  PopupMenuItem<ThemeMode> _appearanceItem(
    ThemeMode mode,
    String label,
    IconData icon,
    ThemeMode currentMode,
    Color selectedAccent,
  ) {
    return PopupMenuItem<ThemeMode>(
      value: mode,
      child: Row(
        children: [
          Icon(
            icon,
            size: 19,
            color: currentMode == mode ? selectedAccent : null,
          ),
          const SizedBox(width: 10),
          Expanded(child: Text(label)),
          if (currentMode == mode)
            Icon(Icons.check, size: 18, color: selectedAccent),
        ],
      ),
    );
  }

  /// Resolves a stored avatar path against the API base URL for the header
  /// identity, which remains visible in every portal.
  String? _profileImageUrl(String? picturePath) {
    if (picturePath == null || picturePath.isEmpty) return null;
    if (picturePath.startsWith('http://') ||
        picturePath.startsWith('https://')) {
      return picturePath;
    }
    return Uri.parse(CacaoApi.client.options.baseUrl)
        .resolve(picturePath)
        .toString();
  }

  Widget _sidebar({required bool admin}) {
    final p = Pal.of(context);

    return Container(
      width: 272,
      color: p.sidebar,
      child: SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 20, 20, 16),
              child: Row(
                children: [
                  Image.asset(
                    'assets/images/cacaograde-logo-transparent.png',
                    width: 36,
                    height: 40,
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        RichText(
                          text: TextSpan(
                            style: TextStyle(
                              fontSize: admin ? 16 : 17,
                              fontWeight: FontWeight.w800,
                              color: Colors.white,
                            ),
                            children: [
                              const TextSpan(text: 'Cacao'),
                              TextSpan(
                                text: 'GradeAI',
                                style: TextStyle(color: AppColors.gold),
                              ),
                            ],
                          ),
                        ),
                        Text(
                          widget.brandSubtitle,
                          style: const TextStyle(
                            fontSize: 8.5,
                            letterSpacing: 1,
                            color: Colors.white54,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),

            if (admin) const Divider(height: 1, color: Color(0x1FFFFFFF)),

            Padding(
              padding: const EdgeInsets.fromLTRB(22, 14, 22, 6),
              child: Text(
                widget.sectionLabel,
                style: const TextStyle(
                  fontSize: 10,
                  letterSpacing: 1.2,
                  color: Colors.white54,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),

            Expanded(
              child: ListView(
                padding: const EdgeInsets.fromLTRB(12, 0, 12, 10),
                children: [
                  for (var i = 0; i < widget.items.length; i++)
                    _NavTile(
                      item: widget.items[i],
                      active: i == _index,
                      admin: admin,
                      onTap: () => _goTo(i),
                    ),
                ],
              ),
            ),

            // Footer actions stay bottom-aligned. The admin portal keeps its
            // subtle divider; the farmer portal keeps its portal label below.
            if (admin) const Divider(height: 1, color: Color(0x1FFFFFFF)),

            Padding(
              padding: EdgeInsets.fromLTRB(
                12,
                admin ? 8 : 0,
                12,
                admin ? 14 : 8,
              ),
              child: _NavTile(
                item: const NavItem(Icons.logout, 'Log out'),
                active: false,
                admin: admin,
                onTap: _signOut,
              ),
            ),

            if (!admin)
              Padding(
                padding: const EdgeInsets.fromLTRB(22, 10, 22, 16),
                child: Text(
                  widget.footerText,
                  style: const TextStyle(
                    fontSize: 9,
                    letterSpacing: 1,
                    color: Colors.white54,
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final currentUser = ref.watch(authProvider);
    final wide = MediaQuery.of(context).size.width >= 960;
    final p = Pal.of(context);
    final dark = p.dark;
    // Keep the admin workspace visually distinct without changing other portals.
    final isAdmin = widget.adminMode;

    final pageTitle = widget.titles.isEmpty
        ? widget.breadcrumb
        : widget.titles[_index.clamp(0, widget.titles.length - 1)];
    final descriptions = widget.pageDescriptions;
    final description =
        descriptions != null && _index >= 0 && _index < descriptions.length
        ? descriptions[_index]
        : '';
    final pictureUrl = _profileImageUrl(currentUser?.profilePicture);

    // The admin portal's profile control opens its own page; other portals
    // keep the original read-only header identity.
    final profileIndex = isAdmin
        ? widget.items.indexWhere((item) => item.label == 'Account Settings')
        : -1;
    final screenWidth = MediaQuery.of(context).size.width;
    final identity = Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        CircleAvatar(
          radius: isAdmin ? 17 : 18,
          backgroundColor: AppColors.violet,
          backgroundImage: pictureUrl != null ? NetworkImage(pictureUrl) : null,
          child: pictureUrl == null
              ? Icon(widget.userIcon, size: 18, color: Colors.white)
              : null,
        ),
        // The admin top bar slots this identity into a fixed 46px control, so
        // it stays as a compact avatar there; other portals keep the full name.
        if (screenWidth >= 600 && profileIndex < 0) ...[
          const SizedBox(width: 10),
          Column(
            mainAxisAlignment: MainAxisAlignment.center,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                currentUser?.name ?? widget.userName,
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w800,
                  color: p.text,
                ),
              ),
              Text(
                widget.userRole,
                style: TextStyle(fontSize: 11, color: p.muted),
              ),
            ],
          ),
        ],
      ],
    );

    final main = Container(
      decoration: BoxDecoration(
        color: p.background,
        // Keep the agricultural identity, but fade the photograph behind a
        // translucent cream veil so the farm imagery stays visible without
        // competing with the dashboard content. Admin uses a stronger wash;
        // dark themes keep a deep wash so light text stays readable.
        image: DecorationImage(
          image: const AssetImage('assets/images/cacao-landing-bg.png'),
          fit: BoxFit.cover,
          colorFilter: ColorFilter.mode(
            isAdmin
                ? (dark
                      ? const Color(0x8517110E)
                      : p.cocoa
                      ? const Color(0xB01D0E09)
                      : const Color(0xEBFBF8F2))
                // Farmer light mode gets a soft cream veil so the cacao farm
                // photo remains subtly visible across every Farmer screen.
                : (dark
                      ? const Color(0x8517110E)
                      : p.cocoa
                      ? const Color(0xB01D0E09)
                      : const Color(0xB0FBF6EF)),
            BlendMode.srcOver,
          ),
        ),
      ),
      child: Column(
        children: [
          // Topbar
          Container(
            height: isAdmin ? (screenWidth < 1100 ? 76 : 80) : 72,
            padding: EdgeInsets.symmetric(
              horizontal: isAdmin ? (screenWidth < 1100 ? 16 : 28) : 28,
            ),
            decoration: BoxDecoration(
              color: isAdmin ? p.card : p.card.withValues(alpha: 0.96),
              border: Border(
                bottom: BorderSide(color: p.border.withValues(alpha: 0.75)),
              ),
            ),
            child: Row(
              children: [
                if (!wide)
                  IconButton(
                    onPressed: () {
                      _scaffoldKey.currentState?.openDrawer();
                    },
                    icon: Icon(Icons.menu, color: p.text),
                  ),

                Expanded(
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        widget.breadcrumb,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: isAdmin ? 10.5 : 11,
                          letterSpacing: isAdmin ? 0.1 : 0,
                          color: p.muted,
                        ),
                      ),
                      Text(
                        pageTitle,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: isAdmin
                              ? (screenWidth < 1100 ? 17 : 19)
                              : 20,
                          fontWeight: FontWeight.w800,
                          color: p.text,
                        ),
                      ),
                      if (description.isNotEmpty)
                        Text(
                          description,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(fontSize: 11, color: p.muted),
                        ),
                    ],
                  ),
                ),

                SizedBox(width: 46, height: 46, child: _appearanceButton(p)),

                const SizedBox(width: 4),

                if (profileIndex >= 0)
                  Tooltip(
                    message: 'Open Account Settings',
                    child: SizedBox(
                      width: 46,
                      height: 46,
                      child: InkWell(
                        onTap: () => _goTo(profileIndex),
                        borderRadius: BorderRadius.circular(12),
                        hoverColor: p.soft.withValues(alpha: 0.6),
                        child: Center(child: identity),
                      ),
                    ),
                  )
                else
                  identity,
              ],
            ),
          ),

          // Page content
          Expanded(
            child: SingleChildScrollView(
              padding: EdgeInsets.symmetric(
                horizontal: screenWidth < 600
                    ? 16
                    : isAdmin
                    ? (screenWidth < 1100 ? 24 : 36)
                    : 40,
                vertical: isAdmin ? 24 : 32,
              ),
              child: Center(
                child: ConstrainedBox(
                  constraints: BoxConstraints(maxWidth: isAdmin ? 1500 : 1280),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      if (widget.items.isNotEmpty)
                        KeyedSubtree(
                          key: ValueKey(_index),
                          child: widget.pageBuilder(context, _index, _goTo),
                        ),

                      const SizedBox(height: 30),

                      Text(
                        'CacaoGradeAI · Fermentation Classification & Quality Assessment',
                        style: TextStyle(fontSize: 11, color: p.muted),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );

    return Scaffold(
      key: _scaffoldKey,
      drawer: wide
          ? null
          : Drawer(
              width: isAdmin ? 272 : 270,
              child: _sidebar(admin: isAdmin),
            ),
      bottomNavigationBar: wide ? null : _bottomNav(p),
      body: wide
          ? Row(
              children: [
                _sidebar(admin: isAdmin),
                Expanded(child: main),
              ],
            )
          : main,
    );
  }

  // Bottom navigation for phone-width layouts.
  Widget _bottomNav(Pal p) {
    if (widget.items.isEmpty) {
      return const SizedBox.shrink();
    }

    final crowded = widget.items.length >= 5;

    return Container(
      decoration: BoxDecoration(
        color: p.card,
        border: Border(top: BorderSide(color: p.border)),
      ),
      child: SafeArea(
        top: false,
        child: NavigationBar(
          selectedIndex: _index.clamp(0, widget.items.length - 1),
          onDestinationSelected: _goTo,
          backgroundColor: Colors.transparent,
          height: crowded ? 62 : 68,
          labelBehavior: crowded
              ? NavigationDestinationLabelBehavior.onlyShowSelected
              : NavigationDestinationLabelBehavior.alwaysShow,
          destinations: [
            for (final item in widget.items)
              NavigationDestination(
                icon: Icon(item.icon, size: 22),
                selectedIcon: Icon(item.icon, size: 22),
                label: item.label,
              ),
          ],
        ),
      ),
    );
  }
}

class _NavTile extends StatelessWidget {
  final NavItem item;
  final bool active;
  final bool admin;
  final VoidCallback onTap;

  const _NavTile({
    required this.item,
    required this.active,
    required this.onTap,
    this.admin = false,
  });

  @override
  Widget build(BuildContext context) {
    final radius = Radius.circular(admin ? 10 : 12);

    return Padding(
      padding: const EdgeInsets.only(bottom: 4),
      child: Stack(
        children: [
          Material(
            color: admin
                ? (active
                      ? AppColors.gold.withValues(alpha: 0.14)
                      : Colors.transparent)
                : (active
                      ? Colors.white.withValues(alpha: 0.12)
                      : Colors.transparent),
            borderRadius: BorderRadius.all(radius),
            child: InkWell(
              borderRadius: BorderRadius.all(radius),
              hoverColor: admin ? Colors.white.withValues(alpha: 0.06) : null,
              focusColor: admin ? Colors.white.withValues(alpha: 0.08) : null,
              onTap: onTap,
              child: Padding(
                padding: EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                child: Row(
                  children: [
                    Icon(
                      item.icon,
                      size: admin ? 19 : 20,
                      color: active ? AppColors.gold : Colors.white70,
                    ),

                    const SizedBox(width: 12),

                    Expanded(
                      child: Text(
                        item.label,
                        style: TextStyle(
                          fontSize: admin ? 13 : 13.5,
                          fontWeight: active
                              ? FontWeight.w700
                              : FontWeight.w600,
                          color: active ? Colors.white : Colors.white70,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
          if (admin && active)
            Positioned(
              left: 0,
              top: 9,
              bottom: 9,
              child: Container(
                width: 3,
                decoration: BoxDecoration(
                  color: AppColors.gold,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
            ),
        ],
      ),
    );
  }
}
