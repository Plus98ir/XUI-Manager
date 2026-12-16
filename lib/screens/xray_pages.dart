import 'package:flutter/material.dart';

import '../api/panel_api.dart';
import '../l10n.dart';
import '../theme.dart';
import '../utils/format.dart';
import '../utils/json.dart';
import '../utils/xray_edit.dart';
import '../utils/xray_template.dart';
import '../widgets/common.dart';
import '../widgets/data_table.dart';
import '../widgets/glass.dart';
import '../widgets/loader.dart';
import '../widgets/map_form.dart';
import '../widgets/records_screen.dart';
import 'outbound_form.dart';
import 'xray_common.dart';

const _x = '/panel/api/xray';

Future<XrayTemplate> loadXray(PanelApi api) async => XrayTemplate.parse(await api.xrayConfig());

// ---------------------------------------------------------------- basics

const _ips = {
  'geoip:private': 'Private IPs',
  'ext:geoip_IR.dat:ir': '🇮🇷 Iran',
  'geoip:cn': '🇨🇳 China',
  'ext:geoip_RU.dat:ru': '🇷🇺 Russia',
  'geoip:vn': '🇻🇳 Vietnam',
  'geoip:es': '🇪🇸 Spain',
  'geoip:id': '🇮🇩 Indonesia',
  'geoip:ua': '🇺🇦 Ukraine',
  'geoip:tr': '🇹🇷 Türkiye',
  'geoip:br': '🇧🇷 Brazil',
};
const _domains = {
  'ext:geosite_IR.dat:ir': '🇮🇷 Iran',
  r'regexp:.*\.ir$': '🇮🇷 .ir',
  r'regexp:.*\.xn--mgba3a4f16a$': '🇮🇷 .ایران',
  'geosite:cn': '🇨🇳 China',
  r'regexp:.*\.cn$': '🇨🇳 .cn',
  'ext:geosite_RU.dat:ru-available-only-inside': '🇷🇺 Russia',
  r'regexp:.*\.ru$': '🇷🇺 .ru',
  r'regexp:.*\.su$': '🇷🇺 .su',
  r'regexp:.*\.xn--p1ai$': '🇷🇺 .рф',
  r'regexp:.*\.vn$': '🇻🇳 .vn',
};
const _blockDomains = {
  'geosite:category-ads-all': 'Ads (all)',
  'ext:geosite_IR.dat:category-ads-all': 'Ads 🇮🇷',
  'ext:geosite_RU.dat:category-ads-all': 'Ads 🇷🇺',
  'ext:geosite_IR.dat:malware': 'Malware 🇮🇷',
  'ext:geosite_IR.dat:phishing': 'Phishing 🇮🇷',
  'ext:geosite_IR.dat:cryptominers': 'Cryptominers 🇮🇷',
  'geosite:category-porn': 'Adult +18',
  ..._domains,
};
const _services = {
  'geosite:apple': 'Apple',
  'geosite:meta': 'Meta',
  'geosite:google': 'Google',
  'geosite:openai': 'OpenAI',
  'geosite:spotify': 'Spotify',
  'geosite:netflix': 'Netflix',
  'geosite:reddit': 'Reddit',
  'geosite:speedtest': 'Speedtest',
};

/// The panel's "Basics" tab: default outbound, quick routing, logs, stats
/// and limits. Each save writes only what was changed.
class XrayBasicsScreen extends StatelessWidget {
  const XrayBasicsScreen({super.key, required this.api});

  final PanelApi api;

  FF _pick(FMap m, String key, String en, String fa, Map<String, String> known,
      {bool Function(FMap m)? showIf}) {
    // Values typed by hand stay in the list, so saving doesn't lose them.
    final opts = {...known.keys, for (final v in asList(m[key])) '$v'}.toList();
    return FF(key, en, fa,
        kind: FK.multi, options: opts, optionLabel: (s, v) => known[v] ?? '$v', showIf: showIf);
  }

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    final title = s.p('General', 'عمومی');
    return LoadPage<(XrayTemplate, FMap)>(
      title: title,
      load: () async {
        final t = await loadXray(api);
        return (t, basicsOf(t, testUrl: asStr(api.xrayExtras['outboundTestUrl']) ?? ''));
      },
      builder: (context, d) {
        final (t, m) = d;
        final hasWarp = t.outboundTags.contains('warp');
        return MapFormScreen(
          title: title,
          initial: m,
          onSave: (v) async {
            if ('${v['testUrl']}' != '${m['testUrl']}') {
              api.xrayExtras['outboundTestUrl'] = '${v['testUrl']}'.trim();
            }
            await saveTemplateEdit(api, (t) => applyBasics(t, m, v));
            if (context.mounted) showRestartSnack(context, api, s.t('saved_restart'));
          },
          groups: [
            FGroup('Basics', 'پایه', Icons.tune_rounded, [
              FF('defaultOutbound', 'Default outbound', 'خروجی پیش‌فرض',
                  kind: FK.select,
                  options: t.outboundTags,
                  help: (
                    'Traffic no rule matches goes here',
                    'ترافیکی که هیچ قانونی نگیردش از اینجا می‌رود'
                  )),
              const FF('freedom', 'Direct: domain strategy', 'مستقیم: استراتژی دامنه',
                  kind: FK.select, options: domainStrategies),
              const FF('eyes', 'Try IPv4 and IPv6 together', 'امتحان هم‌زمان IPv4 و IPv6',
                  kind: FK.toggle, help: ('Happy Eyeballs on the direct outbound', 'Happy Eyeballs روی خروجی مستقیم')),
              FF('eyesDelay', 'Delay before the second (ms)', 'تأخیر تا دومی (ms)',
                  kind: FK.number, showIf: (m) => m['eyes'] == true),
              FF('eyesV6', 'Prefer IPv6', 'اولویت IPv6',
                  kind: FK.toggle, showIf: (m) => m['eyes'] == true),
              const FF('routing', 'Routing: domain strategy', 'مسیریابی: استراتژی دامنه',
                  kind: FK.select, options: ['AsIs', 'IPIfNonMatch', 'IPOnDemand']),
              if (api.isV3) ...[
                const FF('script', 'Routing script', 'اسکریپت مسیریابی', maxLines: 8),
                const FF('testUrl', 'Address for outbound tests', 'آدرس تست خروجی‌ها',
                    hint: 'https://www.google.com/generate_204'),
              ],
            ]),
            FGroup('Quick routing', 'مسیریابی سریع', Icons.alt_route_rounded, [
              const FF('bittorrent', 'Block BitTorrent', 'مسدود کردن بیت‌تورنت', kind: FK.toggle),
              _pick(m, 'blockIp', 'Block IPs', 'مسدود کردن آی‌پی‌ها', _ips),
              _pick(m, 'blockDomain', 'Block domains', 'مسدود کردن دامنه‌ها', _blockDomains),
              _pick(m, 'directIp', 'Direct IPs', 'آی‌پی‌های مستقیم', _ips),
              _pick(m, 'directDomain', 'Direct domains', 'دامنه‌های مستقیم', _domains),
              _pick(m, 'ipv4Domain', 'Over IPv4 only', 'فقط با IPv4', _services),
              if (hasWarp)
                _pick(m, 'warpDomain', 'Through WARP', 'از طریق WARP', _services)
              else
                const FF('', 'Add a WARP outbound to route services through it.',
                    'برای رد کردن سرویس‌ها از WARP، اول خروجی WARP را بسازید.',
                    kind: FK.note),
            ]),
            const FGroup('Log', 'لاگ', Icons.receipt_long_outlined, [
              FF('logLevel', 'Level', 'سطح',
                  kind: FK.select, options: ['none', 'debug', 'info', 'warning', 'error']),
              FF('access', 'Access log', 'لاگ دسترسی',
                  kind: FK.select,
                  options: ['', 'none', './access.log'],
                  help: (
                    'IP limits and the visited-sites log need this file',
                    'محدودیت آی‌پی و لاگ سایت‌ها به این فایل نیاز دارد'
                  )),
              FF('error', 'Error log', 'لاگ خطا',
                  kind: FK.select, options: ['', 'none', './error.log']),
              FF('mask', 'Hide user IPs', 'پنهان کردن آی‌پی کاربران',
                  kind: FK.select, options: ['', 'quarter', 'half', 'full'], optionLabel: _off),
              FF('dnsLog', 'Log DNS', 'ثبت DNS', kind: FK.toggle),
            ]),
            const FGroup('Statistics', 'آمار', Icons.bar_chart_rounded, [
              FF('statsInboundUplink', 'Inbound upload', 'آپلود اینباندها', kind: FK.toggle),
              FF('statsInboundDownlink', 'Inbound download', 'دانلود اینباندها', kind: FK.toggle),
              FF('statsOutboundUplink', 'Outbound upload', 'آپلود خروجی‌ها', kind: FK.toggle),
              FF('statsOutboundDownlink', 'Outbound download', 'دانلود خروجی‌ها',
                  kind: FK.toggle),
              FF('metricsListen', 'Metrics address', 'آدرس متریک', hint: '127.0.0.1:11111'),
              FF('metricsTag', 'Metrics tag', 'تگ متریک'),
            ]),
            const FGroup('Connection limits', 'محدودیت اتصال', Icons.timer_outlined, [
              FF('connIdle', 'Idle timeout (s)', 'مهلت بیکاری (ثانیه)',
                  kind: FK.number, omitEmpty: true, hint: '300'),
              FF('bufferSize', 'Buffer per connection (KB)', 'بافر هر اتصال (KB)',
                  kind: FK.number, omitEmpty: true),
            ]),
          ],
        );
      },
    );
  }
}

String _off(S s, Object? v) => isBlankTag(v) ? s.p('Off', 'خاموش') : '$v';

// ------------------------------------------------------------------- DNS

const _dnsPresets = <String, List<String>>{
  'Google': ['8.8.8.8', '8.8.4.4', '2001:4860:4860::8888', '2001:4860:4860::8844'],
  'Cloudflare': ['1.1.1.1', '1.0.0.1', '2606:4700:4700::1111', '2606:4700:4700::1001'],
  'AdGuard': ['94.140.14.14', '94.140.15.15', '2a10:50c0::ad1:ff', '2a10:50c0::ad2:ff'],
  'AdGuard Family': ['94.140.14.15', '94.140.15.16', '2a10:50c0::bad1:ff', '2a10:50c0::bad2:ff'],
  'Cloudflare Family': ['1.1.1.3', '1.0.0.3', '2606:4700:4700::1113', '2606:4700:4700::1003'],
  'Cloudflare DoH': ['https://cloudflare-dns.com/dns-query'],
  'Google DoH': ['https://dns.google/dns-query'],
  'Quad9 DoH': ['https://dns.quad9.net/dns-query'],
  'AdGuard DoH + DoQ': [
    'https://dns.adguard-dns.com/dns-query',
    'quic+local://dns.adguard-dns.com',
  ],
  'Control D Ads DoH + DoQ': [
    'https://freedns.controld.com/p2',
    'quic+local://p2.freedns.controld.com',
  ],
  'Control D Family DoH + DoQ': [
    'https://freedns.controld.com/p4',
    'quic+local://p4.freedns.controld.com',
  ],
};

const _dnsStrategies = ['UseIP', 'UseIPv4', 'UseIPv6', 'UseSystem'];

/// DNS servers, fixed hosts and FakeDNS.
class XrayDnsScreen extends StatelessWidget {
  const XrayDnsScreen({super.key, required this.api});

  final PanelApi api;

  static bool _on(FMap m) => m['enabled'] == true;

  Future<void> _preset(BuildContext context, FMap m) async {
    final s = S.of(context);
    List<String>? picked;
    await showActions(context, s.p('Ready-made servers', 'سرورهای آماده'), [
      for (final e in _dnsPresets.entries)
        Act(Icons.dns_outlined, e.key, () => picked = e.value, hint: ltr(e.value.first)),
    ]);
    if (picked == null) return;
    m['servers'] = [
      for (final a in picked!) {'address': a}
    ];
  }

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    return LoadPage<FMap>(
      title: 'DNS',
      load: () async => dnsOf(await loadXray(api)),
      builder: (context, m) => MapFormScreen(
        title: 'DNS',
        initial: m,
        onSave: (v) async {
          await saveTemplateEdit(api, (t) => applyDns(t, v));
          if (context.mounted) showRestartSnack(context, api, s.t('saved_restart'));
        },
        groups: [
          FGroup('Servers', 'سرورها', Icons.dns_outlined, [
            const FF('enabled', 'Use Xray’s own DNS', 'استفاده از DNS خود Xray', kind: FK.toggle),
            FF('servers', 'DNS servers', 'سرورهای DNS',
                kind: FK.items,
                showIf: _on,
                newItem: const {'address': ''},
                itemLabel: (x) => [
                      '${x['address']}',
                      if (asList(x['domains']).isNotEmpty) asList(x['domains']).join(', '),
                    ].join('  ←  '),
                item: const [
                  FF('address', 'Address', 'آدرس',
                      required: true, hint: '1.1.1.1 / https://dns.google/dns-query'),
                  FF('port', 'Port', 'پورت', kind: FK.number, omitEmpty: true, hint: '53'),
                  FF('domains', 'Only for these domains', 'فقط برای این دامنه‌ها',
                      kind: FK.lines, omitEmpty: true, hint: 'geosite:cn'),
                  FF('expectedIPs', 'Expected IPs', 'آی‌پی‌های مورد انتظار',
                      kind: FK.lines, omitEmpty: true, hint: 'geoip:cn'),
                  FF('unexpectedIPs', 'Unwanted IPs', 'آی‌پی‌های ناخواسته',
                      kind: FK.lines, omitEmpty: true),
                  FF('queryStrategy', 'IP version', 'نسخهٔ آی‌پی',
                      kind: FK.select, options: ['', ..._dnsStrategies], def: '', omitEmpty: true),
                  FF('clientIP', 'Client IP', 'آی‌پی کلاینت', omitEmpty: true),
                  FF('tag', 'Tag', 'تگ', omitEmpty: true),
                  FF('timeoutMs', 'Timeout (ms)', 'مهلت (ms)',
                      kind: FK.number, omitEmpty: true, hint: '4000'),
                  FF('skipFallback', 'Skip as a fallback', 'استفاده نشدن به‌عنوان جایگزین',
                      kind: FK.toggle, omitEmpty: true),
                  FF('finalQuery', 'Stop after this server', 'توقف بعد از این سرور',
                      kind: FK.toggle, omitEmpty: true),
                  FF('disableCache', 'No cache', 'بدون کش', kind: FK.toggle, omitEmpty: true),
                  FF('serveStale', 'Serve old answers', 'پاسخ از کش منقضی',
                      kind: FK.toggle, omitEmpty: true),
                  FF('serveExpiredTTL', 'Old answers for (s)', 'مدت پاسخ منقضی (ثانیه)',
                      kind: FK.number, omitEmpty: true),
                ]),
            FF('', 'Ready-made servers', 'سرورهای آماده',
                kind: FK.button, icon: Icons.auto_awesome_outlined, action: _preset, showIf: _on),
          ]),
          const FGroup('Options', 'گزینه‌ها', Icons.tune_rounded, showIf: _on, [
            FF('tag', 'Tag', 'تگ'),
            FF('queryStrategy', 'IP version', 'نسخهٔ آی‌پی',
                kind: FK.select, options: _dnsStrategies, def: 'UseIP'),
            FF('clientIp', 'Client IP', 'آی‌پی کلاینت', omitEmpty: true),
            FF('disableCache', 'No cache', 'بدون کش', kind: FK.toggle, omitEmpty: true),
            FF('disableFallback', 'No fallback', 'بدون جایگزین',
                kind: FK.toggle, omitEmpty: true),
            FF('disableFallbackIfMatch', 'No fallback for matched domains',
                'بدون جایگزین برای دامنه‌های مشخص',
                kind: FK.toggle, omitEmpty: true),
            FF('enableParallelQuery', 'Ask all servers at once', 'پرسش هم‌زمان از همهٔ سرورها',
                kind: FK.toggle, omitEmpty: true),
            FF('useSystemHosts', 'Use the server’s hosts file', 'استفاده از فایل hosts سرور',
                kind: FK.toggle, omitEmpty: true),
            FF('serveStale', 'Serve old answers', 'پاسخ از کش منقضی',
                kind: FK.toggle, omitEmpty: true),
            FF('serveExpiredTTL', 'Old answers for (s)', 'مدت پاسخ منقضی (ثانیه)',
                kind: FK.number, omitEmpty: true),
            FF('script', 'Script', 'اسکریپت', omitEmpty: true, maxLines: 8),
          ]),
          const FGroup('Fixed hosts', 'هاست‌های ثابت', Icons.push_pin_outlined, showIf: _on, [
            FF('hosts', 'Hosts', 'هاست‌ها',
                kind: FK.pairs,
                hint: 'example.com: 1.2.3.4, 5.6.7.8',
                help: ('One per line; several IPs with a comma', 'هر خط یکی؛ چند آی‌پی با ویرگول')),
          ]),
          const FGroup('FakeDNS', 'FakeDNS', Icons.theater_comedy_outlined, showIf: _on, [
            FF('fakedns', 'Pools', 'بازه‌ها',
                kind: FK.items,
                newItem: {'ipPool': '198.18.0.0/15', 'poolSize': 65535},
                itemLabel: _pool,
                item: [
                  FF('ipPool', 'IP range', 'بازهٔ آی‌پی', required: true),
                  FF('poolSize', 'Size', 'اندازه', kind: FK.number),
                ]),
          ]),
        ],
      ),
    );
  }
}

String _pool(FMap p) => '${p['ipPool']}  ·  ${p['poolSize']}';

// ------------------------------------------------------------- balancers

/// Load balancers with their live pick, and the observers they rely on.
class BalancersScreen extends StatefulWidget {
  const BalancersScreen({super.key, required this.api});

  final PanelApi api;

  @override
  State<BalancersScreen> createState() => _BalancersScreenState();
}

class _BalancersScreenState extends State<BalancersScreen> with XrayTemplateEditor {
  @override
  PanelApi get api => widget.api;

  Map<String, dynamic> _live = {};

  static const _names = {
    'random': ('Random', 'تصادفی'),
    'roundRobin': ('Round robin', 'نوبتی'),
    'leastPing': ('Lowest ping', 'کمترین پینگ'),
    'leastLoad': ('Least load', 'کمترین بار'),
  };

  static String _type(Rec b) => asStr(asMap(b['strategy'])['type']) ?? 'random';

  @override
  void initState() {
    super.initState();
    loadTemplate();
  }

  @override
  Future<void> onTemplateLoaded() async {
    final tags = tpl?.balancerTags ?? const [];
    if (!api.isV3 || tags.isEmpty) return;
    try {
      final v = await api.post('$_x/balancerStatus', form: {'tags': tags.join(',')});
      if (mounted) {
        setState(() => _live = v is List
            ? {for (final e in v) '${asMap(e)['tag']}': e}
            : asMap(v));
      }
    } catch (_) {
      // Xray may be stopped; the list still works.
    }
  }

  List<String> get _outTags => {
        for (final t in tpl!.outboundTags)
          if (!t.startsWith('_bl_')) t,
        ...api.extraOutboundTags,
      }.toList();

  Future<void> _edit(int? i) async {
    final s = S.of(context);
    final t = tpl!;
    final old = i == null ? <String, dynamic>{} : deepCopy(t.balancers[i]);
    final fb = t.fallbackBalancer(old['fallbackTag']);
    final others = t.balancerTags.where((b) => b != old['tag']).toList();
    final m = await editMap(
      context,
      title: i == null ? s.p('New balancer', 'بالانسر جدید') : '${old['tag']}',
      json: true,
      initial: {
        'tag': '',
        'selector': <dynamic>[],
        'strategy': {'type': 'random'},
        ...old,
        if (fb != null) 'fallbackTag': 'balancer:$fb',
      },
      groups: (m) {
        final load = pathGet(m, 'strategy.type') == 'leastLoad';
        return [
          FGroup('Balancer', 'بالانسر', Icons.balance_rounded, [
            const FF('tag', 'Tag', 'تگ', required: true),
            FF('selector', 'Outbounds', 'خروجی‌ها',
                kind: FK.multi,
                options: {..._outTags, for (final x in asList(m['selector'])) '$x'}.toList()),
            FF('strategy.type', 'How to choose', 'روش انتخاب',
                kind: FK.select,
                options: _names.keys.toList(),
                def: 'random',
                optionLabel: (s, v) {
                  final n = _names[v];
                  return n == null ? '$v' : s.p(n.$1, n.$2);
                }),
            FF('fallbackTag', 'When none works', 'وقتی هیچ‌کدام کار نکند',
                kind: FK.select,
                options: ['', ..._outTags, for (final b in others) 'balancer:$b'],
                def: '',
                omitEmpty: true,
                optionLabel: (s, v) => isBlankTag(v)
                    ? s.p('Nothing', 'هیچ')
                    : '$v'.startsWith('balancer:')
                        ? '⚖ ${'$v'.substring(9)}'
                        : '$v'),
          ]),
          if (load)
            const FGroup('Least load', 'کمترین بار', Icons.speed_rounded, [
              FF('strategy.settings.expected', 'Outbounds to keep', 'تعداد خروجی منتخب',
                  kind: FK.number, omitEmpty: true),
              FF('strategy.settings.maxRTT', 'Max ping', 'بیشترین پینگ',
                  omitEmpty: true, hint: '1s'),
              FF('strategy.settings.tolerance', 'Allowed failures (0–1)', 'خطای مجاز (۰ تا ۱)',
                  kind: FK.decimal, omitEmpty: true),
              FF('strategy.settings.baselines', 'Ping steps', 'پله‌های پینگ',
                  kind: FK.lines, omitEmpty: true, hint: '500ms'),
              FF('strategy.settings.costs', 'Weights', 'وزن‌ها',
                  kind: FK.items,
                  omitEmpty: true,
                  itemLabel: _cost,
                  newItem: {'regexp': false, 'match': '', 'value': 1},
                  item: [
                    FF('match', 'Outbound tag', 'تگ خروجی', required: true),
                    FF('value', 'Weight', 'وزن', kind: FK.decimal),
                    FF('regexp', 'Tag is a pattern', 'تگ یک الگوست', kind: FK.toggle),
                  ]),
            ]),
        ];
      },
      validate: (s, m) {
        final tag = '${m['tag']}'.trim();
        if (tag.startsWith('_bl_') || {..._outTags, ...others}.contains(tag)) {
          return s.p('This tag is taken.', 'این تگ گرفته شده است.');
        }
        if (asList(m['selector']).isEmpty) {
          return s.p('Pick at least one outbound.', 'حداقل یک خروجی انتخاب کنید.');
        }
        return null;
      },
    );
    if (m == null || !mounted) return;
    if (_type(m) != 'leastLoad') asMap(m['strategy']).remove('settings');
    final tag = m['tag'] = '${m['tag']}'.trim();
    final before = t.encode();
    change(() => t.putBalancer(i, m));
    if (t.balancerLoops(tag)) {
      setState(() => tpl = XrayTemplate.parse(before));
      showSnack(context,
          s.p('These balancers fall back to each other.', 'این بالانسرها جایگزین همدیگرند.'),
          error: true);
    }
  }

  Future<void> _delete(String tag) async {
    final s = S.of(context);
    final n = tpl!.rules.where((r) => r['balancerTag'] == tag).length;
    if (await confirmDialog(context,
        title: s.p('Delete balancer "$tag"?', 'بالانسر «$tag» حذف شود؟'),
        message: n == 0 ? null : s.p('$n rules that use it go too.', '$n قانونی که از آن استفاده می‌کند هم حذف می‌شود.'),
        action: s.t('delete'),
        danger: true)) {
      change(() => tpl!.removeBalancer(tag));
    }
  }

  Future<void> _force(Rec b) async {
    final s = S.of(context);
    final tag = '${b['tag']}';
    Future<void> set(String target) async {
      if (await runBusy(context,
          () => api.post('$_x/balancerOverride', form: {'tag': tag, 'target': target}))) {
        onTemplateLoaded();
      }
    }

    await showActions(context, s.p('Send "$tag" to…', 'هدایت «$tag» به…'), [
      Act(Icons.auto_mode_rounded, s.p('Automatic', 'خودکار'), () => set('')),
      for (final t in _outTags) Act(Icons.call_split_rounded, t, () => set(t)),
    ]);
  }

  Future<void> _observer() async {
    final s = S.of(context);
    final t = tpl!;
    final burst = t.root['burstObservatory'] != null;
    final key = burst ? 'burstObservatory' : 'observatory';
    if (t.root[key] == null) {
      showSnack(
          context,
          s.p('No balancer needs a health check yet. Use "Lowest ping", "Least load" or a fallback.',
              'هنوز هیچ بالانسری به بررسی سلامت نیاز ندارد. «کمترین پینگ»، «کمترین بار» یا جایگزین را انتخاب کنید.'));
      return;
    }
    final m = await editMap(
      context,
      title: s.p('Health check', 'بررسی سلامت'),
      json: true,
      initial: asMap(t.root[key]),
      fields: burst
          ? const [
              FF('pingConfig.destination', 'Test address', 'آدرس تست', required: true),
              FF('pingConfig.interval', 'Every', 'هر', hint: '1m'),
              FF('pingConfig.timeout', 'Timeout', 'مهلت', hint: '5s'),
              FF('pingConfig.sampling', 'Results kept', 'تعداد نتیجهٔ نگه‌داشته',
                  kind: FK.number),
              FF('pingConfig.httpMethod', 'Request', 'نوع درخواست',
                  kind: FK.select, options: ['HEAD', 'GET'], def: 'HEAD'),
              FF('pingConfig.connectivity', 'Address to check the server’s own internet',
                  'آدرس بررسی اینترنت خود سرور'),
            ]
          : const [
              FF('probeURL', 'Test address', 'آدرس تست', required: true),
              FF('probeInterval', 'Every', 'هر', hint: '1m'),
              FF('enableConcurrency', 'Test all at once', 'تست هم‌زمان همه', kind: FK.toggle),
            ],
    );
    if (m != null) change(() => t.root[key] = m);
  }

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    final t = tpl;
    return editorPage(
      title: s.p('Balancers', 'بالانسرها'),
      actions: [
        IconButton(
            tooltip: s.p('Health check', 'بررسی سلامت'),
            icon: const Icon(Icons.monitor_heart_outlined),
            onPressed: _observer),
        IconButton(
            tooltip: s.p('New balancer', 'بالانسر جدید'),
            icon: const Icon(Icons.add_rounded),
            onPressed: () => _edit(null)),
      ],
      body: loadingBody() ??
          ListView(padding: pagePad(context), children: [
            GlassTable<Rec>(
              rows: t!.balancers,
              id: (b) => '${b['tag']}',
              search: (b) => '${b['tag']} ${asList(b['selector']).join(' ')}',
              emptyIcon: Icons.balance_rounded,
              emptyTitle: s.p('No balancer yet', 'هنوز بالانسری نیست'),
              cols: [
                TCol(s.p('Balancer', 'بالانسر'), (c, b) {
                  final n = _names[_type(b)];
                  return Cell2('${b['tag']}',
                      bottom: n == null ? _type(b) : s.p(n.$1, n.$2),
                      leading: Icon(Icons.balance_rounded,
                          size: 20, color: Theme.of(c).colorScheme.primary));
                }, sort: (b) => '${b['tag']}'.toLowerCase(), flex: 4),
                TCol(s.t('outbounds'), (c, b) => Text(ltr('${asList(b['selector']).length}')),
                    sort: (b) => asList(b['selector']).length, flex: 2),
                TCol(s.p('Now', 'اکنون'), (c, b) {
                  final l = asMap(_live['${b['tag']}']);
                  final forced = asStr(l['override']) ?? '';
                  final now = forced.isNotEmpty ? forced : asList(l['selected']).join(', ');
                  return Text(now.isEmpty ? '—' : now,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                          fontSize: 12.5, color: forced.isNotEmpty ? warnColor : null));
                }, flex: 4, end: true),
              ],
              onTap: (b) => showActions(context, '${b['tag']}', [
                Act(Icons.edit_outlined, s.t('edit'), () => _edit(t.balancers.indexOf(b))),
                if (api.isV3)
                  Act(Icons.push_pin_outlined, s.p('Force one outbound', 'انتخاب دستی خروجی'),
                      () => _force(b),
                      hint: s.p('Until Xray restarts', 'تا ری‌استارت بعدی Xray')),
                Act(Icons.delete_outline_rounded, s.t('delete'), () => _delete('${b['tag']}'),
                    danger: true),
              ]),
            ),
          ]),
    );
  }
}

String _cost(FMap c) => '${c['match']}  ×${c['value']}';

// ---------------------------------------------------------- route tester

/// Asks the running Xray where a connection would go.
class RouteTestScreen extends StatefulWidget {
  const RouteTestScreen({super.key, required this.api});

  final PanelApi api;

  @override
  State<RouteTestScreen> createState() => _RouteTestScreenState();
}

class _RouteTestScreenState extends State<RouteTestScreen> {
  final FMap _m = {'target': '', 'port': 443, 'network': 'tcp'};
  Rec? _result;
  bool _busy = false;

  Future<void> _run() async {
    final s = S.of(context);
    final target = '${_m['target']}'.trim().replaceFirst(RegExp('^https?://'), '').split('/').first;
    if (target.isEmpty) {
      showSnack(context, s.p('Type a domain or an IP.', 'دامنه یا آی‌پی را بنویسید.'), error: true);
      return;
    }
    final isIp = RegExp(r'^[0-9.]+$').hasMatch(target) || target.contains(':');
    setState(() => _busy = true);
    try {
      final r = await widget.api.post('$_x/routeTest', form: {
        isIp ? 'ip' : 'domain': target,
        'port': '${_m['port'] ?? ''}',
        'network': '${_m['network']}',
        for (final k in ['inboundTag', 'protocol', 'email'])
          if (!isBlank(_m[k])) k: '${_m[k]}',
      });
      if (mounted) setState(() => _result = asMap(r));
    } catch (e) {
      if (mounted) showSnack(context, '$e', error: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    final r = _result;
    final matched = r?['matched'] == true;
    return LoadPage<(List<String>, List<String>, String)>(
      title: s.p('Where does it go?', 'از کجا می‌رود؟'),
      load: () async {
        final t = await loadXray(widget.api);
        final ibs = await widget.api.inbounds();
        final users = await widget.api.users();
        return (
          {...t.inboundTags, for (final i in ibs) if (i.tag.isNotEmpty) i.tag}.toList(),
          {for (final u in users) u.name}.toList(),
          t.outboundTags.firstOrNull ?? '-',
        );
      },
      builder: (context, d) => Scaffold(
        appBar: AppBar(title: Text(s.p('Where does it go?', 'از کجا می‌رود؟'))),
        body: ListView(
          padding: pagePad(context),
          children: [
            Note(s.p('Xray itself answers, with the rules it runs now. Nothing is sent.',
                'خود Xray با قانون‌های فعلی‌اش جواب می‌دهد. چیزی ارسال نمی‌شود.')),
            const SizedBox(height: 12),
            MapFields(map: _m, fields: [
              const FF('target', 'Domain or IP', 'دامنه یا آی‌پی', hint: 'google.com'),
              const FF('port', 'Port', 'پورت', kind: FK.number),
              const FF('network', 'Network', 'شبکه', kind: FK.select, options: ['tcp', 'udp']),
              FF('inboundTag', 'Coming from inbound', 'ورودی از اینباند',
                  kind: FK.select, options: ['', ...d.$1], def: '', optionLabel: _any),
              const FF('protocol', 'Protocol', 'پروتکل',
                  kind: FK.select,
                  options: ['', 'http', 'tls', 'quic', 'bittorrent'],
                  def: '',
                  optionLabel: _any),
              FF('email', 'User', 'کاربر',
                  kind: FK.select, options: ['', ...d.$2], def: '', optionLabel: _any),
            ]),
            FilledButton.icon(
              onPressed: _busy ? null : _run,
              icon: _busy
                  ? const SizedBox.square(
                      dimension: 18, child: CircularProgressIndicator(strokeWidth: 2))
                  : const Icon(Icons.alt_route_rounded),
              label: Text(s.p('Check', 'بررسی')),
              style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(50)),
            ),
            if (r != null) ...[
              const SizedBox(height: 16),
              GlassCard(
                title: s.p('Result', 'نتیجه'),
                icon: Icons.call_split_rounded,
                children: [
                  KV(s.p('Goes out through', 'خروج از'), matched ? '${r['outboundTag']}' : d.$3,
                      ltr: true, color: okColor),
                  KV(
                      s.p('Why', 'علت'),
                      matched
                          ? s.p('A routing rule matched', 'یک قانون مسیریابی آن را گرفت')
                          : s.p('No rule matched, so the default outbound',
                              'هیچ قانونی نگرفت؛ پس خروجی پیش‌فرض')),
                  if (asList(r['groupTags']).isNotEmpty)
                    KV(s.p('Through balancer', 'از بالانسر'), asList(r['groupTags']).join(' › '),
                        ltr: true),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }
}

String _any(S s, Object? v) => isBlankTag(v) ? s.p('Any', 'فرقی ندارد') : '$v';

// ------------------------------------------------------- geo browser

/// What is inside the geosite / geoip files: files, categories, entries.
class GeoBrowserScreen extends StatelessWidget {
  const GeoBrowserScreen({super.key, required this.api});

  final PanelApi api;

  Future<void> _validate(BuildContext context) async {
    final s = S.of(context);
    final text = await askText(context, s.p('Check rules', 'بررسی قانون‌ها'),
        hint: 'geosite:google\ngeoip:ir',
        multiline: true,
        action: s.p('Check', 'بررسی'));
    final tokens = (text ?? '').split(RegExp(r'[\s,]+')).where((t) => t.isNotEmpty).toList();
    if (tokens.isEmpty || !context.mounted) return;
    final issues = <Rec>[];
    bool isIp(String t) => t.startsWith('geoip') || t.contains('geoip');
    final ok = await runBusy(context, () async {
      for (final ip in [true, false]) {
        final part = tokens.where((t) => isIp(t) == ip).toList();
        if (part.isEmpty) continue;
        final r = await api.post('$_x/geodata/validate',
            form: {'tokens': part.join(','), 'kind': ip ? 'ip' : 'domain'});
        issues.addAll(asList(r).map(asMap));
      }
    }, quiet: true);
    if (!ok || !context.mounted) return;
    if (issues.isEmpty) {
      showSnack(context, s.p('All ${tokens.length} are fine.', 'هر ${tokens.length} مورد درست است.'));
      return;
    }
    showActions(context, s.p('${issues.length} problems', '${issues.length} مشکل'), const [],
        top: Column(children: [
          for (final i in issues)
            KV('${i['token']}', _reason(s, '${i['reason']}'), color: badColor),
        ]));
  }

  static String _reason(S s, String r) => switch (r) {
        'categoryMissing' => s.p('No such category', 'چنین دسته‌ای نیست'),
        'fileMissing' => s.p('No such file', 'چنین فایلی نیست'),
        'syntax' => s.p('Not a valid rule', 'قانون نامعتبر است'),
        'attributeMissing' => s.p('No such attribute', 'چنین ویژگی‌ای نیست'),
        'wrongKind' => s.p('Wrong kind (geosite vs geoip)', 'نوع اشتباه (geosite یا geoip)'),
        _ => r,
      };

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    return RecordsScreen(
      title: s.p('Geo files content', 'محتوای فایل‌های Geo'),
      load: () async =>
          [for (final f in asList(await api.get('$_x/geodata/files'))) asMap(f)],
      id: (r) => '${r['name']}',
      search: (r) => '${r['name']}',
      menu: (context, _, __) => [
        Act(Icons.fact_check_outlined, s.p('Check rules', 'بررسی قانون‌ها'),
            () => _validate(context),
            hint: s.p('Are these geosite / geoip names real?',
                'این نام‌های geosite و geoip وجود دارند؟')),
      ],
      dim: (r) => !isBlank(r['error']),
      onTap: (context, r, _) => isBlank(r['error'])
          ? Navigator.push(
              context,
              MaterialPageRoute(
                  builder: (_) => _GeoPage(api: api, file: '${r['name']}')))
          : showSnack(context, '${r['error']}', error: true),
      cols: [
        TCol(s.p('File', 'فایل'),
            (c, r) => Cell2('${r['name']}',
                bottom: fmtBytes(asInt(r['size']) ?? 0, decimals: 1),
                color: isBlank(r['error']) ? null : badColor,
                leading: Icon(Icons.public_rounded,
                    size: 20, color: Theme.of(c).colorScheme.primary)),
            sort: (r) => '${r['name']}',
            flex: 5),
        TCol(s.p('Categories', 'دسته‌ها'), (c, r) => Text(ltr('${r['categories'] ?? 0}')),
            sort: (r) => asInt(r['categories']) ?? 0, flex: 3, end: true),
      ],
    );
  }
}

/// Categories of a geo file, or the entries of one [code]; loaded by page.
class _GeoPage extends StatefulWidget {
  const _GeoPage({required this.api, required this.file, this.code});

  final PanelApi api;
  final String file;
  final String? code;

  @override
  State<_GeoPage> createState() => _GeoPageState();
}

class _GeoPageState extends State<_GeoPage> {
  static const _size = 50;
  String _q = '';
  int _page = 0;

  String _rule(String code) {
    final f = widget.file.toLowerCase();
    if (f == 'geosite.dat') return 'geosite:${code.toLowerCase()}';
    if (f == 'geoip.dat') return 'geoip:${code.toLowerCase()}';
    return 'ext:${widget.file}:${code.toLowerCase()}';
  }

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    final g = SoftColors.of(context);
    final code = widget.code;
    return Scaffold(
      appBar: AppBar(
        title: Text(code == null ? widget.file : _rule(code)),
        actions: [
          if (code != null)
            IconButton(
                tooltip: s.t('copy'),
                icon: const Icon(Icons.copy_rounded),
                onPressed: () => copyText(context, _rule(code))),
        ],
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
            child: TextField(
              textDirection: TextDirection.ltr,
              decoration: InputDecoration(
                  isDense: true,
                  prefixIcon: const Icon(Icons.search_rounded),
                  hintText: s.p('Search', 'جستجو')),
              onSubmitted: (v) => setState(() {
                _q = v.trim();
                _page = 0;
              }),
            ),
          ),
          Expanded(
            child: Loader<Rec>(
              key: ValueKey('$_q#$_page'),
              load: () async => asMap(await widget.api.get(
                  '$_x/geodata/${code == null ? 'categories' : 'entries'}',
                  query: {
                    'file': widget.file,
                    if (code != null) 'code': code,
                    'q': _q,
                    'offset': '${_page * _size}',
                    'limit': '$_size',
                  })),
              builder: (context, d, _) {
                final items = asList(d['items']);
                final total = asInt(d['total']) ?? items.length;
                final pages = (total / _size).ceil().clamp(1, 1 << 30);
                return ListView(
                  padding: pagePad(context),
                  children: [
                    if (items.isEmpty)
                      EmptyView(
                          icon: Icons.search_off_rounded,
                          title: s.p('Nothing found', 'چیزی پیدا نشد')),
                    for (final e in items.map(asMap))
                      code == null
                          ? MenuRow(
                              icon: Icons.label_outline_rounded,
                              title: '${e['code']}',
                              subtitle: s.p('${e['entries']} entries', '${e['entries']} مورد'),
                              onTap: () => Navigator.push(
                                  context,
                                  MaterialPageRoute(
                                      builder: (_) => _GeoPage(
                                          api: widget.api,
                                          file: widget.file,
                                          code: '${e['code']}'))),
                            )
                          : KV('${e['kind']}', '${e['value']}', ltr: true),
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        Expanded(
                            child: Text(s.p('$total in total', 'کل: $total'),
                                style: TextStyle(color: g.muted, fontSize: 12.5))),
                        IconButton(
                            tooltip: s.p('Previous page', 'صفحهٔ قبل'),
                            icon: const Icon(Icons.chevron_left_rounded),
                            onPressed: _page == 0 ? null : () => setState(() => _page--)),
                        Text(ltr('${_page + 1} / $pages')),
                        IconButton(
                            tooltip: s.p('Next page', 'صفحهٔ بعد'),
                            icon: const Icon(Icons.chevron_right_rounded),
                            onPressed:
                                _page + 1 >= pages ? null : () => setState(() => _page++)),
                      ],
                    ),
                  ],
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

// ----------------------------------------------- outbound subscriptions

/// Links whose servers the panel adds to Xray as outbounds and refreshes.
class OutboundSubsScreen extends StatelessWidget {
  const OutboundSubsScreen({super.key, required this.api});

  final PanelApi api;

  static const _p = '$_x/outbound-subs';

  Future<void> _form(BuildContext context, VoidCallback reload, [Rec? old]) async {
    final s = S.of(context);
    final ok = await Navigator.push<bool>(
      context,
      MaterialPageRoute(
        builder: (_) => MapFormScreen(
          title: old == null ? s.p('New subscription', 'اشتراک جدید') : '${old['remark']}',
          initial: {
            'remark': '',
            'url': '',
            'tagPrefix': '',
            'userAgent': '',
            'updateInterval': 600,
            'enabled': true,
            'allowPrivate': false,
            'allowInsecure': false,
            'prepend': false,
            for (final e in (old ?? const <String, dynamic>{}).entries)
              if (_keys.contains(e.key)) e.key: e.value,
          },
          groups: [
            FGroup('Subscription', 'اشتراک', Icons.rss_feed_rounded, [
              const FF('remark', 'Name', 'نام'),
              const FF('url', 'Link', 'لینک', required: true, hint: 'https://…'),
              const FF('tagPrefix', 'Tag prefix', 'پیشوند تگ', hint: 'de-'),
              const FF('updateInterval', 'Refresh every (s)', 'به‌روزرسانی هر (ثانیه)',
                  kind: FK.number),
              const FF('userAgent', 'User agent', 'User agent'),
              const FF('enabled', 'Enabled', 'فعال', kind: FK.toggle),
              const FF('prepend', 'Put before the other outbounds', 'قبل از بقیهٔ خروجی‌ها',
                  kind: FK.toggle,
                  help: (
                    'The first one becomes the default outbound',
                    'اولین مورد، خروجی پیش‌فرض می‌شود'
                  )),
              const FF('allowPrivate', 'Allow private addresses', 'آدرس‌های خصوصی مجاز',
                  kind: FK.toggle),
              const FF('allowInsecure', 'Allow a bad certificate', 'گواهی نامعتبر مجاز',
                  kind: FK.toggle),
              FF('', 'Show what it contains', 'دیدن محتوای لینک',
                  kind: FK.button, icon: Icons.visibility_outlined, action: _preview),
            ]),
          ],
          onSave: (m) => api.post(old == null ? _p : '$_p/${old['id']}', form: _body(m)),
        ),
      ),
    );
    if (ok == true) reload();
  }

  static const _keys = {
    'remark',
    'url',
    'tagPrefix',
    'userAgent',
    'updateInterval',
    'enabled',
    'allowPrivate',
    'allowInsecure',
    'prepend',
  };
  static Map<String, String> _body(Rec m) => {for (final k in _keys) k: '${m[k] ?? ''}'};

  Future<void> _preview(BuildContext context, FMap m) async {
    final s = S.of(context);
    var tags = <String>[];
    final ok = await runBusy(context, () async {
      final r = await api.post('$_p/parse', form: _body(m), timeout: const Duration(seconds: 60));
      final list = r is List ? r : asList(asMap(r)['outbounds']);
      tags = [
        for (final o in list.map(asMap))
          '${o['tag'] ?? '?'}  ·  ${o['protocol'] ?? ''}  ${outboundTarget(o) ?? ''}'
      ];
    }, quiet: true);
    if (!ok || !context.mounted) return;
    await showActions(context, s.p('${tags.length} outbounds', '${tags.length} خروجی'), const [],
        top: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (final t in tags.take(100))
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 4),
                child: Text(t, textDirection: TextDirection.ltr, style: const TextStyle(fontSize: 13)),
              ),
          ],
        ));
  }

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    Future<void> run(BuildContext c, VoidCallback reload, String path,
        [Map<String, String>? form]) async {
      if (await runBusy(c, () => api.post('$_p/$path', form: form ?? const {}))) reload();
    }

    return RecordsScreen(
      title: s.p('Outbound subscriptions', 'اشتراک‌های خروجی'),
      load: () async => [for (final r in asList(await api.get(_p))) asMap(r)],
      id: (r) => '${r['id']}',
      name: (r) => isBlank(r['remark']) ? '${r['url']}' : '${r['remark']}',
      search: (r) => '${r['remark']} ${r['url']} ${r['tagPrefix']}',
      emptyIcon: Icons.rss_feed_rounded,
      emptyTitle: s.p('No subscription yet', 'هنوز اشتراکی نیست'),
      onAdd: _form,
      addLabel: s.p('New subscription', 'اشتراک جدید'),
      dim: (r) => r['enabled'] == false,
      filters: [
        TFilter('err', s.p('With an error', 'خطادار'), (r) => !isBlank(r['lastError']),
            color: badColor),
      ],
      cols: [
        TCol(s.p('Name', 'نام'), (c, r) {
          final at = asInt(r['lastUpdated']) ?? 0;
          return Cell2(isBlank(r['remark']) ? '${r['url']}' : '${r['remark']}',
              bottom: !isBlank(r['lastError'])
                  ? '${r['lastError']}'
                  : at == 0
                      ? s.p('Never refreshed', 'هنوز گرفته نشده')
                      : fmtDate(DateTime.fromMillisecondsSinceEpoch(at < 1e11 ? at * 1000 : at)),
              color: isBlank(r['lastError']) ? null : badColor);
        }, sort: (r) => '${r['remark']}'.toLowerCase(), flex: 6),
        TCol(s.t('outbounds'), (c, r) => Text(ltr('${r['outboundCount'] ?? 0}')),
            sort: (r) => asInt(r['outboundCount']) ?? 0, flex: 3, end: true),
      ],
      actions: (context, r, reload) => [
        Act(Icons.edit_outlined, s.t('edit'), () => _form(context, reload, r)),
        Act(Icons.refresh_rounded, s.p('Refresh now', 'به‌روزرسانی الان'),
            () => run(context, reload, '${r['id']}/refresh')),
        Act(Icons.arrow_upward_rounded, s.t('move_up'),
            () => run(context, reload, '${r['id']}/move', {'dir': 'up'})),
        Act(Icons.arrow_downward_rounded, s.t('move_down'),
            () => run(context, reload, '${r['id']}/move', {'dir': 'down'})),
        Act(Icons.delete_outline_rounded, s.t('delete'), () async {
          if (await confirmDialog(context,
                  title: s.p('Delete this subscription?', 'این اشتراک حذف شود؟'),
                  message: s.p('Its outbounds leave Xray too.', 'خروجی‌هایش هم از Xray حذف می‌شود.'),
                  action: s.t('delete'),
                  danger: true) &&
              context.mounted) {
            await run(context, reload, '${r['id']}/del');
          }
        }, danger: true),
      ],
    );
  }
}
