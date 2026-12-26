import 'dart:convert';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';

import '../data/account.dart';
import '../data/cloud_sync.dart' show SyncState;
import '../services.dart';
import 'motion.dart';
import 'screens/login_screen.dart';
import 'screens/settings_screen.dart';
import 'screens/sync_screen.dart' show SyncScreen, SyncStart;
import 'cards/profile_id_card.dart';
import 'glass.dart';
import 'nav.dart';
import 'style.dart';
import 'widgets.dart';

/// 3.0.8 (Apu): profile pic select — gallery/files se photo chuno,
/// chhoti (max 320px) karke base64 mein save hoti hai, sab platform.
Future<String?> pickProfilePhoto() async {
  try {
    final r = await FilePicker.pickFiles(type: FileType.image);
    if (r.isEmpty) return null;
    final bytes = await r.first.readAsBytes();
    if (bytes.isEmpty) return null;
    final codec = await ui.instantiateImageCodec(bytes);
    final frame = await codec.getNextFrame();
    final img = frame.image;
    const maxSide = 320.0;
    final scale = maxSide / (img.width > img.height ? img.width : img.height);
    final w = scale >= 1 ? img.width.toDouble() : img.width * scale;
    final h = scale >= 1 ? img.height.toDouble() : img.height * scale;
    final rec = ui.PictureRecorder();
    ui.Canvas(rec).drawImageRect(
      img,
      ui.Rect.fromLTWH(0, 0, img.width.toDouble(), img.height.toDouble()),
      ui.Rect.fromLTWH(0, 0, w, h),
      ui.Paint()..filterQuality = ui.FilterQuality.high,
    );
    final small = await rec.endRecording().toImage(w.round(), h.round());
    final png = await small.toByteData(format: ui.ImageByteFormat.png);
    if (png == null) return null;
    return base64Encode(png.buffer.asUint8List());
  } catch (_) {
    return null;
  }
}

/// Round avatar with the account's first letter (or a person icon).
/// [customPhoto] = Apu ki chuni hui profile pic sabse upar dikhe.
class AccountAvatar extends StatelessWidget {
  final SavedAccount? account;
  final double size;
  final bool customPhoto;
  const AccountAvatar({super.key, this.account, this.size = 40, this.customPhoto = false});
  @override
  Widget build(BuildContext context) {
    final p = BytePalette.of(context);
    final a = account;
    final custom = customPhoto ? Services.i.settings.profilePhoto : null;
    final photo = a?.photo;
    Uint8List? customBytes;
    if (custom != null) {
      try {
        customBytes = base64Decode(custom);
      } catch (_) {}
    }
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(color: p.avatar, shape: BoxShape.circle),
      clipBehavior: Clip.antiAlias,
      alignment: Alignment.center,
      child: customBytes != null
          ? Image.memory(customBytes, width: size, height: size, fit: BoxFit.cover, errorBuilder: (_, _, _) => _letter(a, size))
          : photo != null && photo.isNotEmpty
          ? Image(image: imageProviderFor(photo)!, width: size, height: size, fit: BoxFit.cover, errorBuilder: (_, _, _) => _letter(a, size))
          : _letter(a, size),
    );
  }

  Widget _letter(SavedAccount? a, double size) => a == null
      ? Icon(Icons.person_rounded, color: Colors.white, size: size * 0.6)
      : Text(
          a.initial,
          style: TextStyle(color: Colors.white, fontSize: size * 0.45, fontWeight: FontWeight.w600),
        );
}

/// The avatar at the top right of every page; tap → Switch account.
class ProfileButton extends StatelessWidget {
  const ProfileButton({super.key});
  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Listenable.merge([Services.i.account, Services.i.settings]),
      builder: (context, _) => Tooltip(
        message: 'Account',
        child: Pressable(
          onTap: () => showAccountSwitcher(context),
          child: AccountAvatar(key: const ValueKey('profile-avatar'), account: Services.i.account.active, size: 40, customPhoto: true),
        ),
      ),
    );
  }
}

/// Profile photo choose / change / remove sheet (3.0.8, Apu).
Future<void> _profilePhotoSheet(BuildContext context) {
  final has = Services.i.settings.profilePhoto != null;
  return showByteSheet<void>(
    context: context,
    useRootNavigator: true,
    builder: (c) => SafeArea(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const SizedBox(height: 8),
          AccountAvatar(account: Services.i.account.active, size: 84, customPhoto: true),
          const SizedBox(height: 12),
          ListTile(
            leading: const Icon(Icons.photo_library_outlined),
            title: Text(has ? 'Change photo' : 'Choose photo'),
            subtitle: const Text('Gallery / files se apni photo select karo'),
            onTap: () async {
              Navigator.pop(c);
              final picked = await pickProfilePhoto();
              if (picked != null) {
                Services.i.settings.profilePhoto = picked;
                if (context.mounted) toast(context, 'Profile photo lag gayi');
              }
            },
          ),
          if (has)
            ListTile(
              leading: const Icon(Icons.delete_outline_rounded),
              title: const Text('Remove photo'),
              onTap: () {
                Services.i.settings.profilePhoto = null;
                Navigator.pop(c);
              },
            ),
          const SizedBox(height: 8),
        ],
      ),
    ),
  );
}

Future<void> showAccountSwitcher(BuildContext context) {
  return showGeneralDialog(
    context: context,
    barrierDismissible: true,
    barrierLabel: 'Close',
    barrierColor: Colors.black.withValues(alpha: 0.18),
    // 4.0.1: poori screen ka animated backdrop blur sabse mehenga tha;
    // ab sirf spring scale/fade (glass card ka apna blur ek hi hai).
    transitionDuration: ByteMotion.reduced(context) ? Duration.zero : ByteMotion.dialog,
    pageBuilder: (ctx, _, _) => const _Switcher(),
    transitionBuilder: (ctx, a, _, child) {
      if (ByteMotion.reduced(ctx)) return child;
      return AnimatedBuilder(
        animation: a,
        child: child,
        builder: (context, child) {
          final t = ByteMotion.bouncy.transform(a.value.clamp(0.0, 1.0));
          return Opacity(
            opacity: ByteMotion.fade.transform(a.value.clamp(0.0, 1.0)).clamp(0.0, 1.0),
            child: Transform.scale(scale: 0.94 + 0.06 * t, alignment: Alignment.topRight, child: child),
          );
        },
      );
    },
  );
}

class _Switcher extends StatelessWidget {
  const _Switcher();
  @override
  Widget build(BuildContext context) {
    final p = BytePalette.of(context);
    final top = MediaQuery.paddingOf(context).top;
    final acc = Services.i.account;
    void go(Widget page) {
      Navigator.of(context).pop();
      // Open inside the current tab so the bars stay, like any other page.
      final push = pushInCurrentTab;
      if (push != null) {
        push(page);
      } else {
        Navigator.of(context).push(MaterialPageRoute(builder: (_) => page));
      }
    }

    return Align(
      alignment: Alignment.topCenter,
      child: Padding(
        padding: EdgeInsets.fromLTRB(14, top + 6, 14, 0),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 440),
          child: Material(
            type: MaterialType.transparency,
            child: GlassBox(
              radius: BorderRadius.circular(28),
              tint: Theme.of(context).brightness == Brightness.dark ? const Color(0xE62A2A2D) : const Color(0xE6FBFBFC),
              child: ListenableBuilder(
                listenable: Listenable.merge([acc, Services.i.cloud, Services.i.sync, Services.i.settings]),
                builder: (context, _) => Padding(
                  padding: const EdgeInsets.fromLTRB(0, 18, 0, 8),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 20),
                        child: Text(acc.signedIn ? 'Switch account' : 'Account', style: BT.title3.copyWith(color: p.label)),
                      ),
                      if (acc.email != null)
                        Padding(
                          padding: const EdgeInsets.fromLTRB(20, 2, 20, 0),
                          child: Text(
                            acc.email!,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: BT.body.copyWith(color: p.secondary, fontSize: 15),
                          ),
                        ),
                      const SizedBox(height: 10),
                      for (final a in acc.accounts)
                        _row(
                          context,
                          leading: AccountAvatar(account: a, size: 42, customPhoto: a.key == acc.activeKey),
                          title: a.name,
                          sub: a.handle ?? (a.email ?? 'No channel'),
                          trailing: a.key == acc.activeKey ? Icon(Icons.check_rounded, color: p.label) : null,
                          onTap: () async {
                            Navigator.pop(context);
                            await acc.switchTo(a.key);
                            Services.i.feedVersion.value++;
                          },
                        ),
                      if (!acc.signedIn)
                        _row(context, leading: const AccountAvatar(size: 42), title: 'Not signed in', sub: 'Sign in to see your YouTube Music playlists'),
                      _row(
                        context,
                        icon: Icons.person_add_alt_1_outlined,
                        title: acc.signedIn ? 'Add account' : 'Sign in with Google',
                        sub: acc.signedIn ? null : 'Your YouTube Music playlists and likes',
                        onTap: () {
                          // Full screen: the bars must not cover Google's form.
                          final nav = Navigator.of(context, rootNavigator: true);
                          Navigator.of(context).pop();
                          nav.push(MaterialPageRoute(builder: (_) => const LoginScreen()));
                        },
                      ),
                      if (acc.accounts.isNotEmpty)
                        _row(context, icon: Icons.manage_accounts_outlined, title: 'Manage accounts', onTap: () => go(const ManageAccountsScreen())),
                      const Divider(height: 14, indent: 20, endIndent: 20),
                      // Byte's own account: same likes, playlists and settings everywhere
                      if (Services.i.cloud.signedIn) ...[
                        _row(
                          context,
                          key: const ValueKey('acct-byte'),
                          icon: Icons.cloud_done_outlined,
                          title: 'Byte account',
                          sub: '${Services.i.cloud.email} · ${switch (Services.i.sync.state) { SyncState.synced => 'Synced', SyncState.syncing => 'Syncing…', SyncState.offline => 'Offline — will sync', SyncState.notReady => 'Sync not switched on', SyncState.error => 'Sign in again to sync', SyncState.signedOut => 'Signed out' }}',
                          onTap: () => go(const SyncScreen()),
                        ),
                        _row(
                          context,
                          key: const ValueKey('acct-sync-now'),
                          icon: Icons.sync_rounded,
                          title: 'Sync now',
                          sub: 'Likes, playlists and history to every device',
                          onTap: () {
                            Navigator.of(context).pop();
                            Services.i.sync.syncNow();
                          },
                        ),
                      ]
                      else ...[
                        _row(
                          context,
                          key: const ValueKey('acct-create'),
                          icon: Icons.person_add_rounded,
                          title: 'Create Byte account',
                          sub: 'Email + password · same Byte on every phone',
                          onTap: () => go(const SyncScreen(startWith: SyncStart.create)),
                        ),
                        _row(
                          context,
                          key: const ValueKey('acct-login'),
                          icon: Icons.login_rounded,
                          title: 'Log in to Byte',
                          onTap: () => go(const SyncScreen(startWith: SyncStart.login)),
                        ),
                      ],
                      // 3.0.8 (Apu): profile pic select karne ka option.
                      _row(
                        context,
                        key: const ValueKey('acct-profile-photo'),
                        leading: AccountAvatar(account: acc.active, size: 42, customPhoto: true),
                        title: 'Profile photo',
                        sub: Services.i.settings.profilePhoto == null ? 'Apni photo lagao' : 'Photo lagi hai · badlo ya hatao',
                        onTap: () => _profilePhotoSheet(context),
                      ),
                      // 4.0 (Apu): Profile ID card — stats wala card, share/save image.
                      _row(
                        context,
                        key: const ValueKey('acct-id-card'),
                        icon: Icons.badge_outlined,
                        title: 'My Byte ID card',
                        sub: 'Listening stats wala card · share ya save karo',
                        onTap: () => showProfileIdCard(context),
                      ),
                      _row(context, icon: Icons.settings_outlined, title: 'Settings', onTap: () => go(const SettingsScreen())),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _row(BuildContext context, {Key? key, Widget? leading, IconData? icon, required String title, String? sub, Widget? trailing, VoidCallback? onTap}) {
    final p = BytePalette.of(context);
    return InkWell(
      key: key,
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 9),
        child: Row(
          children: [
            SizedBox(
              width: 42,
              child: Center(child: leading ?? Icon(icon, size: 26, color: p.label)),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: BT.body.copyWith(color: p.label),
                  ),
                  if (sub != null)
                    Text(
                      sub,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: BT.caption.copyWith(color: p.secondary),
                    ),
                ],
              ),
            ),
            ?trailing,
          ],
        ),
      ),
    );
  }
}
