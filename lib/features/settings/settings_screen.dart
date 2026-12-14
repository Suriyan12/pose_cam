import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/preferences.dart';
import '../../core/theme/app_theme.dart';
import '../../shared/widgets/pill.dart';
import '../monetization/monetization.dart';
import '../reference/reference_service.dart';
import 'app_info.dart';

/// Public pages the app links to.
abstract final class AppLinks {
  /// Hosted with GitHub Pages from docs/privacy-policy.md.
  static final privacyPolicy = Uri.parse('https://suriyan12.github.io/pose_cam/privacy-policy.html');
}

Future<void> _openExternal(Uri url) => launchUrl(url, mode: LaunchMode.externalApplication);

/// Defaults for the camera, storage information, privacy statement and About.
class SettingsScreen extends StatefulWidget {
  const SettingsScreen({
    super.key,
    required this.preferences,
    this.referenceService,
    this.appInfo = const AppInfoService(),
    this.openUrl,
  });

  final AppPreferences preferences;
  final ReferenceService? referenceService;
  final AppInfoService appInfo;

  /// Opens a web page (tests replace it); defaults to the browser.
  final Future<void> Function(Uri url)? openUrl;

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  late final ReferenceService _references = widget.referenceService ?? ReferenceService();
  AppInfo? _info;

  @override
  void initState() {
    super.initState();
    widget.appInfo.load().then((i) {
      if (mounted) setState(() => _info = i);
    });
  }

  Future<void> _clearRecents() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Clear recent references?'),
        content: const Text(
          'PoseCam’s copies of your recent reference photos are removed. '
          'The originals in your gallery are not affected.',
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancel')),
          TextButton(
            key: const Key('confirmClearRecents'),
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Clear'),
          ),
        ],
      ),
    );
    if (ok != true) return;
    var removed = 0;
    try {
      for (final r in await _references.recent()) {
        await _references.delete(r);
        removed++;
      }
    } on ReferenceException catch (e) {
      debugPrint('clear recents failed: $e');
    }
    if (mounted) {
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(removed == 1 ? 'Removed 1 reference' : 'Removed $removed references')));
    }
  }

  @override
  Widget build(BuildContext context) {
    final prefs = widget.preferences;
    return Scaffold(
      appBar: AppBar(title: const Text('Settings')),
      body: ListenableBuilder(
        listenable: prefs,
        builder: (context, _) => ListView(
          key: const Key('settingsList'),
          padding: const EdgeInsets.only(bottom: PoseCamSpace.xl),
          children: [
            ...() {
              final (entitlements, ads) = Monetization.of(context);
              return [
                const _Section('PoseCam Pro'),
                ListenableBuilder(
                  listenable: entitlements,
                  builder: (context, _) => ListTile(
                    key: const Key('settingsPro'),
                    leading: const Icon(Icons.workspace_premium, color: PoseCamColors.accent),
                    title: Text(entitlements.isPro ? 'PoseCam Pro is active' : 'Get PoseCam Pro'),
                    subtitle: Text(
                      entitlements.isPro
                          ? 'No ads, unlimited pose match, manual controls and RAW.'
                          : 'Remove ads and unlock unlimited pose match, manual controls and RAW.',
                      style: PoseCamText.caption,
                    ),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: () => showProSheet(context),
                  ),
                ),
                if (kDebugMode)
                  ListenableBuilder(
                    listenable: entitlements,
                    builder: (context, _) => SwitchListTile(
                      key: const Key('settingsSimulatePro'),
                      title: const Text('Simulate Pro (developer builds only)'),
                      value: entitlements.simulatedPro,
                      onChanged: (v) => entitlements.simulatedPro = v,
                    ),
                  ),
                if (ads.privacyOptionsRequired)
                  ListTile(
                    key: const Key('privacyChoices'),
                    leading: const Icon(Icons.privacy_tip_outlined),
                    title: const Text('Ad privacy choices'),
                    onTap: ads.showPrivacyOptions,
                  ),
              ];
            }(),
            const _Section('Camera'),
            _ChoiceRow(
              title: 'Composition grid',
              children: [
                for (final g in GridType.values)
                  Pill(
                    key: ValueKey('settingsGrid_${g.name}'),
                    label: g.label,
                    selected: prefs.grid == g,
                    onTap: () => prefs.grid = g,
                  ),
              ],
            ),
            _ChoiceRow(
              title: 'Self-timer',
              children: [
                for (final t in AppPreferences.timerChoices)
                  Pill(
                    key: ValueKey('settingsTimer_$t'),
                    label: t == 0 ? 'Off' : '${t}s',
                    selected: prefs.timerSeconds == t,
                    onTap: () => prefs.timerSeconds = t,
                  ),
              ],
            ),
            SwitchListTile(
              key: const Key('settingsRaw'),
              title: const Text('Save RAW (DNG)'),
              subtitle: const Text(
                'Adds a DNG next to each JPEG on cameras that support RAW. DNG files are large.',
                style: PoseCamText.caption,
              ),
              value: prefs.raw && Monetization.of(context).$1.raw,
              onChanged: (v) => Monetization.of(context).$1.raw
                  ? prefs.raw = v
                  : showProSheet(context, reason: 'RAW (DNG) photos are part of PoseCam Pro.'),
            ),
            const _Section('Reference overlay'),
            SwitchListTile(
              key: const Key('settingsPoseMatch'),
              title: const Text('Pose match'),
              subtitle: const Text(
                'Shows how closely the person in view matches the pose in the reference, even at 0% '
                'opacity. Runs on this phone only; nothing is uploaded or saved in your photos.',
                style: PoseCamText.caption,
              ),
              value: prefs.poseMatch,
              onChanged: (v) => prefs.poseMatch = v,
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: PoseCamSpace.m),
              child: Row(
                children: [
                  const Expanded(child: Text('Starting opacity')),
                  Text(
                    '${(prefs.defaultOpacity * 100).round()}%',
                    key: const Key('settingsOpacityLabel'),
                    style: PoseCamText.label,
                  ),
                ],
              ),
            ),
            Slider(
              key: const Key('settingsOpacity'),
              value: prefs.defaultOpacity,
              divisions: 20,
              onChanged: (v) => prefs.defaultOpacity = v,
            ),
            ListTile(
              key: const Key('clearRecents'),
              leading: const Icon(Icons.delete_sweep_outlined),
              title: const Text('Clear recent references'),
              onTap: _clearRecents,
            ),
            const _Section('Storage'),
            const ListTile(
              leading: Icon(Icons.folder_outlined),
              title: Text('Pictures/PoseCam'),
              subtitle: Text(
                'Photos are saved to your device’s shared Pictures folder at full resolution.',
                style: PoseCamText.caption,
              ),
            ),
            const _Section('Privacy'),
            const ListTile(
              key: Key('privacyStatement'),
              leading: Icon(Icons.lock_outline),
              title: Text('Your photos stay on your device'),
              subtitle: Text(
                'Photos, reference images and pose detection never leave your phone, and there is no account. '
                'The free version shows ads from Google AdMob, which uses the internet and your advertising ID '
                '(you can reset it in Android settings). PoseCam Pro has no ads; it is bought through '
                'Google Play, and PoseCam never sees your payment details.',
                style: PoseCamText.caption,
              ),
            ),
            ListTile(
              key: const Key('permissionsInfo'),
              leading: const Icon(Icons.verified_user_outlined),
              title: const Text('Permissions'),
              subtitle: Text(_permissionsText(_info), style: PoseCamText.caption),
            ),
            const _Section('About'),
            ListTile(
              key: const Key('aboutVersion'),
              leading: const Icon(Icons.camera_outlined),
              title: const Text('PoseCam'),
              subtitle: Text(
                _info == null
                    ? 'Recreate photos with a reference overlay.'
                    : 'Version ${_info!.versionName} (${_info!.versionCode})',
                style: PoseCamText.caption,
              ),
            ),
            ListTile(
              key: const Key('privacyPolicy'),
              leading: const Icon(Icons.policy_outlined),
              title: const Text('Privacy policy'),
              trailing: const Icon(Icons.open_in_new, size: 18),
              onTap: () => (widget.openUrl ?? _openExternal)(AppLinks.privacyPolicy),
            ),
            ListTile(
              key: const Key('licenses'),
              leading: const Icon(Icons.description_outlined),
              title: const Text('Open-source licenses'),
              onTap: () =>
                  showLicensePage(context: context, applicationName: 'PoseCam', applicationVersion: _info?.versionName),
            ),
          ],
        ),
      ),
    );
  }

  static String _permissionsText(AppInfo? info) {
    if (info == null) return 'Camera only.';
    final names = <String?>[
      for (final p in info.permissions)
        switch (p) {
          'android.permission.CAMERA' => 'Camera (to take photos)',
          'android.permission.INTERNET' => 'Internet (ads in the free version)',
          'com.google.android.gms.permission.AD_ID' => 'Advertising ID (ads in the free version)',
          'com.android.vending.BILLING' => 'Google Play billing (PoseCam Pro subscription)',
          'android.permission.ACCESS_ADSERVICES_AD_ID' ||
          'android.permission.ACCESS_ADSERVICES_ATTRIBUTION' ||
          'android.permission.ACCESS_ADSERVICES_TOPICS' => null,
          // Android 17 grants this implicitly to apps holding INTERNET (debug builds only here).
          'android.permission.ACCESS_LOCAL_NETWORK' => 'Local network (implied by Internet on Android 17+)',
          'android.permission.ACCESS_NETWORK_STATE' => 'Network state (ads)',
          // Declared by WorkManager, which Google's on-device pose library uses for background
          // housekeeping. Granted at install without a prompt; they give no access to your data.
          'android.permission.WAKE_LOCK' => 'Keep device awake (pose library background tasks)',
          'android.permission.RECEIVE_BOOT_COMPLETED' => 'Run at startup (pose library background tasks)',
          'android.permission.FOREGROUND_SERVICE' => 'Foreground service (pose library background tasks)',
          _ => p.replaceFirst('android.permission.', ''),
        },
    ];
    // Android's Privacy Sandbox ad permissions are listed together.
    final sandbox = info.permissions.any((p) => p.startsWith('android.permission.ACCESS_ADSERVICES'));
    final shown = [...names.whereType<String>(), if (sandbox) 'Android ad services (ads in the free version)'];
    return shown.isEmpty ? 'None.' : shown.join('\n');
  }
}

class _Section extends StatelessWidget {
  const _Section(this.title);

  final String title;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(PoseCamSpace.m, PoseCamSpace.l, PoseCamSpace.m, PoseCamSpace.s),
    child: Text(title.toUpperCase(), style: PoseCamText.label),
  );
}

class _ChoiceRow extends StatelessWidget {
  const _ChoiceRow({required this.title, required this.children});

  final String title;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: PoseCamSpace.m, vertical: PoseCamSpace.s),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(title),
        const SizedBox(height: PoseCamSpace.s),
        Wrap(runSpacing: PoseCamSpace.s, children: children),
      ],
    ),
  );
}
