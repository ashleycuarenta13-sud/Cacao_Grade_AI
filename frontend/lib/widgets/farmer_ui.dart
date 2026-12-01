import 'package:flutter/material.dart';

import 'package:cacao/theme.dart';
import 'package:cacao/widgets/widgets.dart';

/// Shared layout constants for the Farmer Portal.
///
/// Keeping the spacing scale in one place makes margins, padding and the gap
/// between sections consistent across every Farmer screen on mobile and web.
abstract final class FarmerSpacing {
  /// 4 — hairline separation inside a control.
  static const double xs = 4;

  /// 8 — tight grouping (badge + label, icon + text).
  static const double sm = 8;

  /// 12 — standard inner padding for compact tiles.
  static const double md = 12;

  /// 16 — standard inner padding for cards and between form fields.
  static const double lg = 16;

  /// 20 — comfortable padding for cards on small screens.
  static const double xl = 20;

  /// 24 — gap between major sections on a page.
  static const double section = 24;

  /// Standard inner padding for a [SurfaceCard] on Farmer screens.
  static const EdgeInsets cardPadding = EdgeInsets.all(20);
}

/// Shared corner-radius scale for the Farmer Portal.
abstract final class FarmerRadius {
  /// Cards and panels (matches the shared [SurfaceCard]).
  static const double card = 18;

  /// Inner tiles, banners and image frames inside a card.
  static const double inner = 12;

  /// Inputs, buttons and small controls.
  static const double control = 10;
}

/// Header used inside Farmer content panels.
///
/// It is deliberately Farmer-only so Admin panels keep their existing chrome.
/// The icon tile gives each section a recognizable anchor without adding
/// decorative artwork or extra color.
class FarmerPanelHeader extends StatelessWidget {
  final IconData icon;
  final String title;
  final String subtitle;
  final Widget? trailing;
  final Color? accent;

  const FarmerPanelHeader({
    super.key,
    required this.icon,
    required this.title,
    required this.subtitle,
    this.trailing,
    this.accent,
  });

  @override
  Widget build(BuildContext context) {
    final p = Pal.of(context);
    final color = accent ?? p.accent;

    return Padding(
      padding: const EdgeInsets.only(bottom: FarmerSpacing.md + 2),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Container(
            width: 34,
            height: 34,
            decoration: BoxDecoration(
              color: color.withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(FarmerRadius.control),
            ),
            child: Icon(icon, color: color, size: 18),
          ),
          const SizedBox(width: FarmerSpacing.md),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w800,
                    color: p.text,
                    height: 1.2,
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  subtitle,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 11.5, color: p.muted, height: 1.3),
                ),
              ],
            ),
          ),
          if (trailing != null) ...[
            const SizedBox(width: FarmerSpacing.sm),
            trailing!,
          ],
        ],
      ),
    );
  }
}

/// Small labelled divider used to group related fields without adding another
/// nested card.
class FarmerFormSectionLabel extends StatelessWidget {
  final String label;
  final IconData? icon;

  const FarmerFormSectionLabel({super.key, required this.label, this.icon});

  @override
  Widget build(BuildContext context) {
    final p = Pal.of(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: FarmerSpacing.sm),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          if (icon != null) ...[
            Icon(icon, size: 14, color: p.accent),
            const SizedBox(width: FarmerSpacing.sm),
          ],
          Text(
            label.toUpperCase(),
            style: TextStyle(
              fontSize: 10,
              letterSpacing: 0.9,
              fontWeight: FontWeight.w800,
              color: p.muted,
            ),
          ),
          const SizedBox(width: FarmerSpacing.md),
          Expanded(child: Divider(height: 1, color: p.border)),
        ],
      ),
    );
  }
}

/// Responsive two-column composition for the Farmer dashboard.
///
/// On desktop/web the secondary column stays narrow so charts and status cards
/// remain readable. On phones and tablets the content becomes a single ordered
/// column instead of shrinking the desktop layout.
class FarmerDashboardColumns extends StatelessWidget {
  final List<Widget> primary;
  final List<Widget> secondary;

  /// Explicit mobile ordering. When omitted, [primary] is followed by
  /// [secondary]. Callers use it to keep the established dashboard story on
  /// phones while still getting a two-column web layout.
  final List<Widget>? narrow;

  const FarmerDashboardColumns({
    super.key,
    required this.primary,
    required this.secondary,
    this.narrow,
  });

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, box) {
        if (box.maxWidth < 980) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: narrow ?? [...primary, ...secondary],
          );
        }

        final sideWidth = box.maxWidth >= 1240 ? 340.0 : 310.0;
        return Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: primary,
              ),
            ),
            const SizedBox(width: FarmerSpacing.section),
            SizedBox(
              width: sideWidth,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: secondary,
              ),
            ),
          ],
        );
      },
    );
  }
}

/// Calm, centered state block used for loading, empty and error states on
/// Farmer screens. Keeps titles, detail text and actions consistent while
/// preserving the existing wording callers pass in.
class FarmerStateCard extends StatelessWidget {
  final IconData icon;
  final String title;
  final String detail;
  final bool loading;
  final VoidCallback? onRetry;
  final String? retryLabel;
  final String? actionLabel;
  final VoidCallback? onAction;
  final IconData? actionIcon;

  const FarmerStateCard({
    super.key,
    required this.icon,
    required this.title,
    required this.detail,
    this.loading = false,
    this.onRetry,
    this.retryLabel = 'Try Again',
    this.actionLabel,
    this.onAction,
    this.actionIcon,
  });

  @override
  Widget build(BuildContext context) {
    final p = Pal.of(context);

    final actions = <Widget>[];
    if (onRetry != null) {
      actions.add(
        FilledButton.icon(
          onPressed: onRetry,
          icon: const Icon(Icons.refresh, size: 17),
          label: Text(retryLabel ?? 'Try Again'),
        ),
      );
    }
    if (onAction != null) {
      actions.add(
        OutlinedButton.icon(
          onPressed: onAction,
          icon: Icon(actionIcon ?? Icons.login, size: 17),
          label: Text(actionLabel ?? 'Sign In Again'),
        ),
      );
    }

    return SurfaceCard(
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 6),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (loading)
              Padding(
                padding: const EdgeInsets.only(bottom: FarmerSpacing.md),
                child: SizedBox(
                  width: 30,
                  height: 30,
                  child: CircularProgressIndicator(
                    strokeWidth: 2.5,
                    color: p.accent,
                  ),
                ),
              )
            else
              Icon(icon, size: 34, color: p.muted),
            const SizedBox(height: FarmerSpacing.sm),
            Text(
              title,
              textAlign: TextAlign.center,
              style: TextStyle(
                fontWeight: FontWeight.w800,
                color: p.text,
                height: 1.3,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              detail,
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 12, color: p.muted, height: 1.45),
            ),
            if (actions.isNotEmpty) ...[
              const SizedBox(height: FarmerSpacing.md),
              Wrap(
                spacing: FarmerSpacing.md,
                runSpacing: FarmerSpacing.md,
                alignment: WrapAlignment.center,
                children: actions,
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// Centered, padded loading row for inline sections.
class FarmerLoadingBlock extends StatelessWidget {
  final String message;

  const FarmerLoadingBlock({super.key, required this.message});

  @override
  Widget build(BuildContext context) {
    final p = Pal.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: FarmerSpacing.xl),
      child: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            SizedBox(
              width: 24,
              height: 24,
              child: CircularProgressIndicator(
                strokeWidth: 2.5,
                color: p.accent,
              ),
            ),
            const SizedBox(height: FarmerSpacing.md),
            Text(
              message,
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 12, color: p.muted),
            ),
          ],
        ),
      ),
    );
  }
}
