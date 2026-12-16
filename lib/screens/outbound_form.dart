import 'package:flutter/material.dart';

import '../l10n.dart';
import '../utils/json.dart';
import '../utils/random.dart';
import '../widgets/map_form.dart';

/// Every outbound protocol the panel's own form offers (3x-ui 3.12).
const outboundProtocols = [
  'vless',
  'vmess',
  'trojan',
  'shadowsocks',
  'socks',
  'http',
  'hysteria',
  'wireguard',
  'amneziawg',
  'masque',
  'freedom',
  'blackhole',
  'dns',
  'loopback',
  'openvpn',
];

const domainStrategies = [
  'AsIs',
  'UseIP',
  'UseIPv4',
  'UseIPv6',
  'UseIPv6v4',
  'UseIPv4v6',
  'ForceIP',
  'ForceIPv6v4',
  'ForceIPv6',
  'ForceIPv4v6',
  'ForceIPv4',
];

const utlsFingerprints = [
  '',
  'chrome',
  'firefox',
  'safari',
  'ios',
  'android',
  'edge',
  '360',
  'qq',
  'random',
  'randomized',
  'randomizednoalpn',
  'unsafe',
];

const _networks = {
  'tcp': 'RAW (TCP)',
  'kcp': 'mKCP',
  'ws': 'WebSocket',
  'grpc': 'gRPC',
  'httpupgrade': 'HTTPUpgrade',
  'xhttp': 'XHTTP',
  'xdrive': 'XDRIVE',
  'hysteria': 'Hysteria',
  'masque': 'MASQUE',
};

const _streamProtocols = {
  'vmess',
  'vless',
  'trojan',
  'shadowsocks',
  'hysteria',
  'masque',
};
const _muxProtocols = {'vmess', 'vless', 'trojan', 'shadowsocks', 'http', 'socks'};

/// A fresh outbound of [protocol] with the panel's defaults.
Map<String, dynamic> newOutbound(String protocol) {
  final (Map<String, dynamic> settings, Map<String, dynamic>? stream) = switch (protocol) {
    'vless' => (
        {'address': '', 'port': 443, 'id': '', 'flow': '', 'encryption': 'none'},
        _tcp,
      ),
    'vmess' => (
        {
          'vnext': [
            {
              'address': '',
              'port': 443,
              'users': [
                {'id': '', 'security': 'auto'}
              ],
            }
          ]
        },
        _tcp,
      ),
    'trojan' => (
        {
          'servers': [
            {'address': '', 'port': 443, 'password': ''}
          ]
        },
        _tcp,
      ),
    'shadowsocks' => (
        {
          'servers': [
            {'address': '', 'port': 443, 'password': '', 'method': '2022-blake3-aes-128-gcm'}
          ]
        },
        _tcp,
      ),
    'socks' || 'http' => (
        {
          'servers': [
            {'address': '', 'port': protocol == 'socks' ? 1080 : 8080, 'users': <dynamic>[]}
          ]
        },
        null,
      ),
    'hysteria' => (
        {'address': '', 'port': 443, 'version': 2},
        {
          'network': 'hysteria',
          'security': 'tls',
          'hysteriaSettings': {'version': 2, 'auth': '', 'udpIdleTimeout': 60},
          'tlsSettings': {
            'serverName': '',
            'alpn': ['h3'],
          },
        },
      ),
    'masque' => (
        {'address': '', 'port': 443},
        {
          'network': 'masque',
          'security': 'tls',
          'masqueSettings': <String, dynamic>{},
          'tlsSettings': {
            'serverName': '',
            'alpn': ['h3'],
          },
        },
      ),
    'wireguard' => (
        {
          'mtu': 1420,
          'secretKey': '',
          'address': ['172.16.0.2/32'],
          'peers': [_peer],
          'noKernelTun': false,
        },
        null,
      ),
    'amneziawg' => (
        {
          'secretKey': '',
          'address': <dynamic>[],
          'jc': 0,
          'jmin': 40,
          'jmax': 100,
          's1': 15,
          's2': 80,
          's3': 12,
          's4': 12,
          'disableCookies': true,
          'peers': [_peer],
        },
        null,
      ),
    'openvpn' => ({'profile': '', 'username': '', 'password': '', 'disabled': false}, null),
    'loopback' => ({'inboundTag': ''}, null),
    _ => (<String, dynamic>{}, null),
  };
  return deepCopy({
    'tag': switch (protocol) {
      'freedom' => 'direct',
      'blackhole' => 'blocked',
      'dns' => 'dns-out',
      _ => protocol,
    },
    'protocol': protocol,
    'settings': settings,
    if (stream != null) 'streamSettings': stream,
  });
}

const _tcp = {
  'network': 'tcp',
  'security': 'none',
  'tcpSettings': {
    'header': {'type': 'none'}
  },
};
const _peer = {
  'publicKey': '',
  'endpoint': '',
  'allowedIPs': ['0.0.0.0/0', '::/0'],
};

/// The form for [initial] (a new or existing outbound); null when left.
Future<Map<String, dynamic>?> editOutbound(
  BuildContext context, {
  required Map<String, dynamic> initial,
  required Set<String> takenTags,
  List<String> dialers = const [],
  List<String> inboundTags = const [],
  bool openvpn = false,
  bool isNew = true,
}) async {
  final s = S.of(context);
  final r = await editMap(
    context,
    title: isNew ? s.t('add_outbound') : '${initial['tag'] ?? s.t('outbounds')}',
    initial: _normalize(initial),
    json: true,
    groups: (m) => outboundGroups(m, dialers: dialers, inboundTags: inboundTags, openvpn: openvpn),
    validate: (s, m) {
      final tag = '${m['tag'] ?? ''}'.trim();
      if (tag.isEmpty) return s.p('The tag is required.', 'تگ لازم است.');
      if (takenTags.contains(tag)) {
        return s.p('Another outbound has this tag.', 'خروجی دیگری همین تگ را دارد.');
      }
      if (tag.startsWith('_bl_')) {
        return s.p('Tags starting with _bl_ are reserved by the panel.',
            'تگ‌هایی که با _bl_ شروع می‌شوند مخصوص خود پنل‌اند.');
      }
      return null;
    },
  );
  return r == null ? null : cleanOutbound(r);
}

/// Old names of the transport keys, so the form finds them.
Map<String, dynamic> _normalize(Map<String, dynamic> o) {
  final m = deepCopy(o);
  final ss = m['streamSettings'];
  if (ss is! Map) return m;
  if (ss['network'] == null && ss['method'] is String) ss['network'] = ss.remove('method');
  for (final (from, to) in [('raw', 'tcp'), ('splithttp', 'xhttp')]) {
    if (ss['network'] == from) ss['network'] = to;
    final old = ss.remove('${from}Settings');
    if (old != null) ss['${to}Settings'] ??= old;
  }
  return m;
}

/// Drops what the chosen protocol, transport and security don't use.
Map<String, dynamic> cleanOutbound(Map<String, dynamic> o) {
  final m = deepCopy(o);
  final protocol = '${m['protocol']}';
  m['tag'] = '${m['tag'] ?? ''}'.trim();
  final ss = asMap(m['streamSettings']);
  final net = ss['network'], sec = ss['security'];
  if (_streamProtocols.contains(protocol)) {
    ss.removeWhere((k, _) => k.endsWith('Settings') &&
        k != '${net}Settings' &&
        k != '${sec}Settings');
    // A transport the form never opened keeps the core's defaults.
  } else {
    ss.removeWhere((k, _) => k != 'sockopt' && k != 'finalmask');
  }
  final mask = asMap(ss['finalmask'])..removeWhere((_, v) => isBlank(v));
  mask.isEmpty ? ss.remove('finalmask') : ss['finalmask'] = mask;
  final sock = asMap(ss['sockopt']);
  final eyes = asMap(sock['happyEyeballs']);
  if (eyes.isEmpty) sock.remove('happyEyeballs');
  if (sock['domainStrategy'] == 'AsIs') sock.remove('domainStrategy');
  sock.isEmpty ? ss.remove('sockopt') : ss['sockopt'] = sock;
  ss.isEmpty ? m.remove('streamSettings') : m['streamSettings'] = ss;

  final st = asMap(m['settings']);
  if (protocol == 'socks' || protocol == 'http') {
    for (final srv in asList(st['servers'])) {
      if (srv is Map) {
        srv['users'] = [
          for (final u in asList(srv['users']))
            if ('${asMap(u)['user'] ?? ''}'.isNotEmpty) u
        ];
      }
    }
  }
  if (protocol == 'freedom') {
    // Freedom resolves through sockopt; the old places only cause warnings.
    st
      ..remove('domainStrategy')
      ..remove('targetStrategy');
    m.remove('targetStrategy');
    final f = asMap(st['fragment']);
    if (['length', 'interval', 'maxSplit'].every((k) => isBlank(f[k]))) st.remove('fragment');
  }
  if (m['targetStrategy'] == '' || m['targetStrategy'] == 'AsIs') m.remove('targetStrategy');
  final resp = asMap(st['response']);
  if (protocol == 'blackhole' && isBlank(resp['type'])) st.remove('response');
  if (asMap(st['reverse']).isNotEmpty && isBlank(asMap(st['reverse'])['tag'])) {
    st.remove('reverse');
  }
  m['settings'] = st;

  final flow = st['flow'];
  final mux = asMap(m['mux']);
  final muxOk = _muxProtocols.contains(protocol) && isBlank(flow) && net != 'xhttp';
  if (mux['enabled'] != true || !muxOk) m.remove('mux');
  if (protocol == 'openvpn') {
    m.removeWhere((k, _) => !{'tag', 'protocol', 'settings'}.contains(k));
  }
  return m;
}

const _sniffTypes = ['http', 'tls', 'quic', 'fakedns'];

List<FF> _sniffing(String p) => [
      FF('$p.enabled', 'Sniffing', 'تشخیص مقصد (Sniffing)', kind: FK.toggle),
      FF('$p.destOverride', 'Detect', 'تشخیص از روی',
          kind: FK.multi, options: _sniffTypes, showIf: (m) => pathGet(m, '$p.enabled') == true),
      FF('$p.metadataOnly', 'Metadata only', 'فقط متادیتا',
          kind: FK.toggle, showIf: (m) => pathGet(m, '$p.enabled') == true),
      FF('$p.routeOnly', 'Route only', 'فقط برای مسیریابی',
          kind: FK.toggle, showIf: (m) => pathGet(m, '$p.enabled') == true),
      FF('$p.ipsExcluded', 'Excluded IPs', 'آی‌پی‌های مستثنا',
          kind: FK.lines, omitEmpty: true, showIf: (m) => pathGet(m, '$p.enabled') == true),
      FF('$p.domainsExcluded', 'Excluded domains', 'دامنه‌های مستثنا',
          kind: FK.lines, omitEmpty: true, showIf: (m) => pathGet(m, '$p.enabled') == true),
    ];

Future<String?> _wgKey(BuildContext _, FMap __) async => randomWireguardKey();

List<FF> _peerFields(String psk) => [
      const FF('publicKey', 'Public key', 'کلید عمومی', required: true),
      const FF('endpoint', 'Endpoint', 'آدرس سرور', hint: 'example.com:51820', required: true),
      FF(psk, 'Pre-shared key', 'کلید مشترک', omitEmpty: true),
      const FF('allowedIPs', 'Allowed IPs', 'آی‌پی‌های مجاز', kind: FK.lines, omitEmpty: true),
      const FF('keepAlive', 'Keep-alive (s)', 'Keep-alive (ثانیه)',
          kind: FK.number, omitEmpty: true),
    ];

List<FF> _protocolFields(FMap m, List<String> inboundTags) {
  final st = asMap(m['settings']);
  String server(String listKey) => st[listKey] is List ? 'settings.$listKey.0' : 'settings';
  List<FF> target(String p) => [
        FF('$p.address', 'Address', 'آدرس', required: true, hint: 'example.com'),
        FF('$p.port', 'Port', 'پورت', kind: FK.number, required: true),
      ];
  switch (m['protocol']) {
    case 'vless':
      final p = server('vnext');
      final u = st['vnext'] is List ? '$p.users.0' : p;
      return [
        ...target(p),
        FF('$u.id', 'ID (UUID)', 'شناسه (UUID)', required: true),
        FF('$u.encryption', 'Encryption', 'رمزنگاری', def: 'none'),
        FF('$u.flow', 'Flow', 'Flow',
            kind: FK.select, options: const ['', 'xtls-rprx-vision', 'xtls-rprx-vision-udp443'],
            def: '',
            showIf: (m) =>
                const {null, 'tcp', 'xhttp', 'xdrive'}
                    .contains(pathGet(m, 'streamSettings.network'))),
        const FF('settings.reverse.tag', 'Reverse proxy tag', 'تگ پروکسی معکوس', omitEmpty: true),
        for (final f in _sniffing('settings.reverse.sniffing'))
          FF(f.path, f.en, f.fa,
              kind: f.kind,
              options: f.options,
              omitEmpty: f.omitEmpty,
              showIf: (m) =>
                  !isBlank(pathGet(m, 'settings.reverse.tag')) && (f.showIf?.call(m) ?? true)),
        FF('settings.testpre', 'Vision pre-connect', 'پیش‌اتصال Vision',
            kind: FK.number,
            omitEmpty: true,
            showIf: (m) => pathGet(m, '$u.flow') == 'xtls-rprx-vision'),
      ];
    case 'vmess':
      final p = server('vnext');
      final u = st['vnext'] is List ? '$p.users.0' : p;
      return [
        ...target(p),
        FF('$u.id', 'ID (UUID)', 'شناسه (UUID)', required: true),
        FF('$u.security', 'Security', 'رمزنگاری',
            kind: FK.select,
            options: const ['auto', 'aes-128-gcm', 'chacha20-poly1305', 'none', 'zero'],
            def: 'auto'),
      ];
    case 'trojan':
      final p = server('servers');
      return [...target(p), FF('$p.password', 'Password', 'رمز', required: true)];
    case 'shadowsocks':
      final p = server('servers');
      return [
        ...target(p),
        FF('$p.password', 'Password', 'رمز', required: true),
        FF('$p.method', 'Method', 'روش رمزنگاری', kind: FK.select, options: const [
          'aes-256-gcm',
          'aes-128-gcm',
          'chacha20-poly1305',
          'chacha20-ietf-poly1305',
          'xchacha20-ietf-poly1305',
          '2022-blake3-aes-128-gcm',
          '2022-blake3-aes-256-gcm',
          '2022-blake3-chacha20-poly1305',
        ]),
        FF('$p.uot', 'UDP over TCP', 'UDP روی TCP', kind: FK.toggle, omitEmpty: true),
        FF('$p.UoTVersion', 'UoT version', 'نسخهٔ UoT',
            kind: FK.select,
            options: const [1, 2],
            def: 1,
            showIf: (m) => pathGet(m, '$p.uot') == true),
      ];
    case 'socks' || 'http':
      final p = server('servers');
      final u = st['servers'] is List ? '$p.users.0' : p;
      return [
        ...target(p),
        FF('$u.user', 'Username', 'نام کاربری'),
        FF('$u.pass', 'Password', 'رمز', kind: FK.secret),
        if (m['protocol'] == 'http')
          const FF('settings.headers', 'Headers', 'هدرها', kind: FK.pairs, omitEmpty: true),
      ];
    case 'hysteria':
      return [
        ...target('settings'),
        const FF('streamSettings.hysteriaSettings.auth', 'Password', 'رمز (auth)'),
        const FF('streamSettings.hysteriaSettings.udpIdleTimeout', 'UDP idle timeout (s)',
            'مهلت بیکاری UDP (ثانیه)',
            kind: FK.number, def: 60),
      ];
    case 'masque':
      const p = 'streamSettings.masqueSettings';
      bool warp(FMap m) => pathGet(m, '$p.warp') != null;
      return [
        ...target('settings'),
        const FF('settings.remoteDNS', 'Remote DNS', 'DNS راه دور',
            kind: FK.lines, omitEmpty: true),
        const FF('$p.host', 'Host', 'هاست', omitEmpty: true),
        const FF('$p.path', 'Path', 'مسیر', omitEmpty: true, hint: '/.well-known/masque/ip/*/*/'),
        FF('$p.user', 'Username', 'نام کاربری', omitEmpty: true, showIf: (m) => !warp(m)),
        FF('$p.pass', 'Password', 'رمز',
            kind: FK.secret, omitEmpty: true, showIf: (m) => !warp(m)),
        FF('$p.warp.privateKey', 'WARP private key', 'کلید خصوصی WARP', showIf: warp),
        FF('$p.warp.publicKey', 'WARP public key', 'کلید عمومی WARP', showIf: warp),
        FF('$p.warp.address', 'WARP addresses', 'آدرس‌های WARP', kind: FK.lines, showIf: warp),
        const FF('$p.headers', 'Headers', 'هدرها', kind: FK.pairs, omitEmpty: true),
      ];
    case 'wireguard':
      return [
        const FF('settings.secretKey', 'Private key', 'کلید خصوصی',
            required: true, suffix: (Icons.autorenew_rounded, _wgKey)),
        const FF('settings.address', 'Local addresses', 'آدرس‌های محلی',
            kind: FK.lines, hint: '172.16.0.2/32'),
        FF('settings.peers', 'Peers', 'سرورها (Peer)',
            kind: FK.items,
            item: _peerFields('preSharedKey'),
            itemLabel: (p) => '${p['endpoint']}',
            newItem: _peer),
        const FF('settings.mtu', 'MTU', 'MTU', kind: FK.number, omitEmpty: true),
        const FF('settings.reserved', 'Reserved', 'Reserved',
            kind: FK.json, omitEmpty: true, help: ('Three numbers, e.g. [1, 2, 3]', 'سه عدد، مثل [1, 2, 3]')),
        const FF('settings.remoteDNS', 'Remote DNS', 'DNS راه دور',
            kind: FK.lines, omitEmpty: true),
        const FF('settings.noKernelTun', 'Userspace tunnel', 'تونل بدون کرنل', kind: FK.toggle),
      ];
    case 'amneziawg':
      return [
        const FF('settings.secretKey', 'Private key', 'کلید خصوصی',
            required: true, suffix: (Icons.autorenew_rounded, _wgKey)),
        const FF('settings.address', 'Local addresses', 'آدرس‌های محلی',
            kind: FK.lines, hint: '10.8.0.2/32'),
        FF('settings.peers', 'Peers', 'سرورها (Peer)',
            kind: FK.items,
            item: _peerFields('presharedKey'),
            itemLabel: (p) => '${p['endpoint']}',
            newItem: _peer),
        const FF('settings.mtu', 'MTU (empty = automatic)', 'MTU (خالی = خودکار)',
            kind: FK.number, omitEmpty: true),
        const FF('settings.listenPort', 'Listen port', 'پورت شنود',
            kind: FK.number, omitEmpty: true),
        const FF('settings.dns', 'DNS', 'DNS', omitEmpty: true),
      ];
    case 'openvpn':
      return const [
        FF('settings.profile', 'Profile (.ovpn text)', 'متن پروفایل (.ovpn)',
            maxLines: 12, required: true),
        FF('settings.profileMode', 'Profile type', 'نوع پروفایل',
            kind: FK.select,
            options: ['', 'expressvpn-manual'],
            def: '',
            omitEmpty: true,
            optionLabel: _ovpnMode),
        FF('settings.username', 'Username', 'نام کاربری'),
        FF('settings.password', 'Password', 'رمز', kind: FK.secret),
        FF('settings.disabled', 'Disabled', 'غیرفعال', kind: FK.toggle),
      ];
    case 'freedom':
      return [
        const FF('streamSettings.sockopt.domainStrategy', 'Domain strategy', 'استراتژی دامنه',
            kind: FK.select, options: domainStrategies, def: 'AsIs'),
        const FF('settings.redirect', 'Redirect', 'تغییر مقصد',
            omitEmpty: true, hint: '127.0.0.1:3366'),
        const FF('settings.userLevel', 'User level', 'سطح کاربر',
            kind: FK.number, omitEmpty: true),
        const FF('settings.proxyProtocol', 'Proxy protocol', 'Proxy protocol',
            kind: FK.select, options: [0, 1, 2], def: 0, omitEmpty: true, optionLabel: _offZero),
      ];
    case 'blackhole':
      return [
        const FF('settings.response.type', 'Answer', 'پاسخ',
            kind: FK.select, options: ['', 'none', 'http', 'custom'], def: '', omitEmpty: true),
        FF('settings.response.customResponseData', 'Custom answer', 'پاسخ دلخواه',
            maxLines: 6,
            omitEmpty: true,
            showIf: (m) => pathGet(m, 'settings.response.type') == 'custom'),
      ];
    case 'dns':
      return [
        const FF('settings.rewriteNetwork', 'Send as', 'ارسال با',
            kind: FK.select, options: ['', 'udp', 'tcp'], def: '', omitEmpty: true),
        const FF('settings.rewriteAddress', 'DNS server', 'سرور DNS',
            omitEmpty: true, hint: '1.1.1.1'),
        const FF('settings.rewritePort', 'Port', 'پورت',
            kind: FK.number, omitEmpty: true, hint: '53'),
        const FF('settings.userLevel', 'User level', 'سطح کاربر',
            kind: FK.number, omitEmpty: true),
        FF('settings.rules', 'Rules', 'قانون‌ها',
            kind: FK.items,
            omitEmpty: true,
            itemLabel: (r) => '${r['action']}  ${r['qType'] ?? '*'}  ${asList(r['domain']).join(', ')}',
            newItem: const {'action': 'direct'},
            item: const [
              FF('action', 'Action', 'کار',
                  kind: FK.select, options: ['direct', 'drop', 'return', 'hijack']),
              FF('qType', 'Query type', 'نوع پرسش', omitEmpty: true, hint: 'A, AAAA, 28'),
              FF('domain', 'Domains', 'دامنه‌ها', kind: FK.lines, omitEmpty: true),
              FF('rCode', 'Answer code', 'کد پاسخ', kind: FK.number, omitEmpty: true),
            ]),
      ];
    case 'loopback':
      return [
        FF('settings.inboundTag', 'Inbound', 'اینباند',
            kind: FK.select, options: inboundTags, def: ''),
        ..._sniffing('settings.sniffing'),
      ];
    default:
      return const [
        FF('settings', 'Settings', 'تنظیمات', kind: FK.json),
      ];
  }
}

String _ovpnMode(S s, Object? v) =>
    v == 'expressvpn-manual' ? 'ExpressVPN (manual)' : s.p('Standard', 'معمولی');
String _offZero(S s, Object? v) => v == 0 || v == null ? s.p('Off', 'خاموش') : '$v';

List<FF> _amneziaFields() => [
      for (final k in ['jc', 'jmin', 'jmax', 's1', 's2', 's3', 's4'])
        FF('settings.$k', k, k, kind: FK.number),
      for (final k in ['h1', 'h2', 'h3', 'h4']) FF('settings.$k', k, k),
      for (final k in ['i1', 'i2', 'i3', 'i4', 'i5']) FF('settings.$k', k, k, omitEmpty: true),
      for (final k in [
        'headerProtectionKey',
        'contentPaddingAddition',
        'rekeyAfterTime',
        'rekeyTimeout',
        'rejectAfterTime',
        'keepaliveTimeout',
        'maxHandshakeAttempts',
      ])
        FF('settings.$k', k, k, omitEmpty: true),
      const FF('settings.randomTrailers', 'Random trailers', 'دنبالهٔ تصادفی', kind: FK.toggle),
      const FF('settings.disableCookies', 'No cookies', 'بدون کوکی', kind: FK.toggle),
    ];

const _freedomTricks = [
  FF('settings.fragment.packets', 'Fragment: packets', 'تکه‌تکه کردن: بسته‌ها',
      hint: 'tlshello, 1-3', omitEmpty: true),
  FF('settings.fragment.length', 'Fragment: length', 'تکه‌تکه کردن: اندازه',
      hint: '100-200', omitEmpty: true),
  FF('settings.fragment.interval', 'Fragment: interval (ms)', 'تکه‌تکه کردن: فاصله (ms)',
      hint: '10-20', omitEmpty: true),
  FF('settings.fragment.maxSplit', 'Fragment: max pieces', 'تکه‌تکه کردن: بیشترین تکه',
      omitEmpty: true),
  FF('settings.noises', 'UDP noise', 'نویز UDP',
      kind: FK.items,
      omitEmpty: true,
      itemLabel: _noiseLabel,
      newItem: {'type': 'rand', 'packet': '10-20', 'delay': '10-16', 'applyTo': 'ip'},
      item: [
        FF('type', 'Type', 'نوع', kind: FK.select, options: ['rand', 'str', 'base64', 'hex']),
        FF('packet', 'Packet', 'بسته'),
        FF('delay', 'Delay (ms)', 'تأخیر (ms)'),
        FF('applyTo', 'Apply to', 'برای', kind: FK.select, options: ['ip', 'ipv4', 'ipv6']),
      ]),
  FF('settings.finalRules', 'Final rules', 'قانون‌های نهایی',
      kind: FK.items,
      omitEmpty: true,
      itemLabel: _finalRuleLabel,
      newItem: {'action': 'block'},
      item: [
        FF('action', 'Action', 'کار', kind: FK.select, options: ['allow', 'block']),
        FF('network', 'Network', 'شبکه',
            kind: FK.select, options: ['', 'tcp', 'udp', 'tcp,udp'], def: '', omitEmpty: true),
        FF('port', 'Port', 'پورت', omitEmpty: true),
        FF('ip', 'IPs', 'آی‌پی‌ها', kind: FK.lines, omitEmpty: true, hint: 'geoip:private'),
        FF('delay', 'Block delay', 'تأخیر مسدودسازی', omitEmpty: true),
        FF('logLevel', 'Log level', 'سطح لاگ', omitEmpty: true),
      ]),
];
String _noiseLabel(FMap n) => '${n['type']}  ${n['packet']}  ${n['delay']}ms';
String _finalRuleLabel(FMap r) =>
    '${r['action']}  ${r['network'] ?? ''} ${r['port'] ?? ''} ${asList(r['ip']).join(', ')}';

List<FF> _transportFields(FMap m) {
  const p = 'streamSettings';
  final protocol = m['protocol'];
  final nets = switch (protocol) {
    'hysteria' => ['hysteria'],
    'masque' => ['masque'],
    'vless' => ['tcp', 'kcp', 'ws', 'grpc', 'httpupgrade', 'xhttp', 'xdrive'],
    _ => ['tcp', 'kcp', 'ws', 'grpc', 'httpupgrade', 'xhttp'],
  };
  final net = pathGet(m, '$p.network') ?? 'tcp';
  return [
    FF('$p.network', 'Transport', 'انتقال',
        kind: FK.select,
        options: nets,
        def: 'tcp',
        optionLabel: (s, v) => _networks[v] ?? '$v',
        onChanged: _networkChanged),
    ...switch (net) {
      'tcp' => [
          const FF('$p.tcpSettings.header.type', 'Disguise', 'پوشش',
              kind: FK.select, options: ['none', 'http'], def: 'none'),
          for (final f in const [
            FF('$p.tcpSettings.header.request.method', 'HTTP method', 'متد HTTP',
                hint: 'GET', omitEmpty: true),
            FF('$p.tcpSettings.header.request.path', 'HTTP paths', 'مسیرهای HTTP',
                kind: FK.lines, omitEmpty: true, hint: '/'),
          ])
            FF(f.path, f.en, f.fa,
                kind: f.kind, hint: f.hint, omitEmpty: true, showIf: _httpHeader),
          const FF('$p.tcpSettings.header.request.headers', 'Request headers (JSON)',
              'هدرهای درخواست (JSON)',
              kind: FK.json, omitEmpty: true, showIf: _httpHeader),
          const FF('$p.tcpSettings.header.response', 'Response (JSON)', 'پاسخ (JSON)',
              kind: FK.json, omitEmpty: true, showIf: _httpHeader),
        ],
      'kcp' => const [
          FF('$p.kcpSettings.mtu', 'MTU', 'MTU', kind: FK.number, def: 1350),
          FF('$p.kcpSettings.tti', 'TTI (ms)', 'TTI (ms)', kind: FK.number, def: 20),
          FF('$p.kcpSettings.uplinkCapacity', 'Upload (MB/s)', 'آپلود (MB/s)',
              kind: FK.number, def: 5),
          FF('$p.kcpSettings.downlinkCapacity', 'Download (MB/s)', 'دانلود (MB/s)',
              kind: FK.number, def: 20),
          FF('$p.kcpSettings.cwndMultiplier', 'CWND multiplier', 'ضریب CWND',
              kind: FK.number, def: 1),
          FF('$p.kcpSettings.maxSendingWindow', 'Max sending window', 'بیشترین پنجرهٔ ارسال',
              kind: FK.number, def: 2097152),
        ],
      'ws' => const [
          FF('$p.wsSettings.path', 'Path', 'مسیر', def: '/'),
          FF('$p.wsSettings.host', 'Host', 'هاست'),
          FF('$p.wsSettings.heartbeatPeriod', 'Heartbeat (s)', 'ضربان (ثانیه)',
              kind: FK.number, omitEmpty: true),
          FF('$p.wsSettings.headers', 'Headers', 'هدرها', kind: FK.pairs, omitEmpty: true),
        ],
      'httpupgrade' => const [
          FF('$p.httpupgradeSettings.path', 'Path', 'مسیر', def: '/'),
          FF('$p.httpupgradeSettings.host', 'Host', 'هاست'),
          FF('$p.httpupgradeSettings.headers', 'Headers', 'هدرها',
              kind: FK.pairs, omitEmpty: true),
        ],
      'grpc' => const [
          FF('$p.grpcSettings.serviceName', 'Service name', 'نام سرویس'),
          FF('$p.grpcSettings.authority', 'Authority', 'Authority', omitEmpty: true),
          FF('$p.grpcSettings.multiMode', 'Multi mode', 'حالت چندتایی', kind: FK.toggle),
        ],
      'xhttp' => _xhttp,
      'xdrive' => const [
          FF('$p.xdriveSettings.service', 'Service', 'سرویس',
              kind: FK.select,
              options: ['google-drive', 'local', 'template', 's3'],
              def: 'google-drive'),
          FF('$p.xdriveSettings.remoteFolder', 'Remote folder', 'پوشهٔ راه دور'),
          FF('$p.xdriveSettings.secrets', 'Secrets', 'رمزها', kind: FK.lines),
          FF('$p.xdriveSettings.s3', 'S3 (JSON)', 'S3 (JSON)', kind: FK.json, omitEmpty: true),
          FF('$p.xdriveSettings', 'All XDRIVE settings (JSON)', 'همهٔ تنظیمات XDRIVE (JSON)',
              kind: FK.json),
        ],
      _ => const <FF>[],
    },
  ];
}

bool _httpHeader(FMap m) => pathGet(m, 'streamSettings.tcpSettings.header.type') == 'http';

void _networkChanged(FMap m) {
  final net = pathGet(m, 'streamSettings.network');
  // The core dials XDRIVE only through Mux.
  if (net == 'xdrive') pathSet(m, 'mux.enabled', true);
  final sec = pathGet(m, 'streamSettings.security');
  if (sec == 'reality' && !const {'tcp', 'grpc', 'xhttp'}.contains(net)) {
    pathSet(m, 'streamSettings.security', 'none');
  }
}

const _x = 'streamSettings.xhttpSettings';
const _placements = ['', 'path', 'header', 'cookie', 'query'];
const _xhttp = [
  FF('$_x.path', 'Path', 'مسیر', def: '/'),
  FF('$_x.host', 'Host', 'هاست'),
  FF('$_x.mode', 'Mode', 'حالت',
      kind: FK.select, options: ['auto', 'packet-up', 'stream-up', 'stream-one'], def: 'auto'),
  FF('$_x.headers', 'Headers', 'هدرها', kind: FK.pairs, omitEmpty: true),
  FF('$_x.xPaddingBytes', 'Padding bytes', 'بایت‌های پرکننده', def: '100-1000'),
  FF('$_x.xPaddingObfsMode', 'Hide the padding', 'پنهان کردن پرکننده',
      kind: FK.toggle, omitEmpty: true),
  FF('$_x.xPaddingKey', 'Padding key', 'کلید پرکننده', omitEmpty: true, showIf: _obfs),
  FF('$_x.xPaddingHeader', 'Padding header', 'هدر پرکننده', omitEmpty: true, showIf: _obfs),
  FF('$_x.xPaddingPlacement', 'Padding place', 'جای پرکننده',
      kind: FK.select,
      options: ['', 'queryInHeader', 'header', 'cookie', 'query'],
      def: '',
      omitEmpty: true,
      showIf: _obfs),
  FF('$_x.xPaddingMethod', 'Padding method', 'روش پرکننده',
      kind: FK.select,
      options: ['', 'repeat-x', 'tokenish'],
      def: '',
      omitEmpty: true,
      showIf: _obfs),
  FF('$_x.uplinkHTTPMethod', 'Upload method', 'متد آپلود',
      kind: FK.select,
      options: ['', 'POST', 'PUT', 'PATCH', 'DELETE', 'OPTIONS', 'GET', 'HEAD'],
      def: '',
      omitEmpty: true),
  FF('$_x.sessionIDPlacement', 'Session ID place', 'جای شناسهٔ نشست',
      kind: FK.select, options: _placements, def: '', omitEmpty: true),
  FF('$_x.sessionIDKey', 'Session ID key', 'کلید شناسهٔ نشست', omitEmpty: true),
  FF('$_x.sessionIDTable', 'Session ID characters', 'نویسه‌های شناسهٔ نشست',
      omitEmpty: true, hint: 'Base62'),
  FF('$_x.sessionIDLength', 'Session ID length', 'طول شناسهٔ نشست',
      omitEmpty: true, hint: '8-16'),
  FF('$_x.seqPlacement', 'Sequence place', 'جای شمارهٔ ترتیب',
      kind: FK.select, options: _placements, def: '', omitEmpty: true),
  FF('$_x.seqKey', 'Sequence key', 'کلید شمارهٔ ترتیب', omitEmpty: true),
  FF('$_x.uplinkDataPlacement', 'Upload data place', 'جای دادهٔ آپلود',
      kind: FK.select,
      options: ['', 'body', 'header', 'cookie', 'auto'],
      def: '',
      omitEmpty: true),
  FF('$_x.uplinkDataKey', 'Upload data key', 'کلید دادهٔ آپلود', omitEmpty: true),
  FF('$_x.uplinkChunkSize', 'Upload chunk size', 'اندازهٔ تکهٔ آپلود', omitEmpty: true),
  FF('$_x.scMaxEachPostBytes', 'Max bytes per POST', 'بیشترین بایت هر POST', omitEmpty: true),
  FF('$_x.scMinPostsIntervalMs', 'Min POST interval (ms)', 'کمترین فاصلهٔ POST (ms)',
      omitEmpty: true),
  FF('$_x.noGRPCHeader', 'No gRPC header', 'بدون هدر gRPC', kind: FK.toggle, omitEmpty: true),
  FF('$_x.xmux', 'XMUX (JSON)', 'XMUX (JSON)',
      kind: FK.json,
      omitEmpty: true,
      help: (
        'maxConcurrency, maxConnections, cMaxReuseTimes, hMaxRequestTimes, hMaxReusableSecs, hKeepAlivePeriod',
        'maxConcurrency, maxConnections, cMaxReuseTimes, hMaxRequestTimes, hMaxReusableSecs, hKeepAlivePeriod'
      )),
  FF('$_x.downloadSettings', 'Separate download path (JSON)', 'مسیر جدای دانلود (JSON)',
      kind: FK.json, omitEmpty: true),
];

bool _obfs(FMap m) => pathGet(m, '$_x.xPaddingObfsMode') == true;

List<FF> _securityFields(FMap m) {
  const p = 'streamSettings', t = '$p.tlsSettings', r = '$p.realitySettings';
  final protocol = m['protocol'];
  final net = pathGet(m, '$p.network') ?? 'tcp';
  final locked = protocol == 'hysteria' || protocol == 'masque';
  bool tls(FMap m) => pathGet(m, '$p.security') == 'tls';
  bool reality(FMap m) => pathGet(m, '$p.security') == 'reality';
  final canReality =
      const {'vless', 'trojan'}.contains(protocol) && const {'tcp', 'grpc', 'xhttp'}.contains(net);
  return [
    FF('$p.security', 'Security', 'امنیت',
        kind: FK.select,
        options: [
          if (!locked) 'none',
          if (net != 'kcp' && net != 'xdrive') 'tls',
          if (canReality) 'reality',
        ],
        def: 'none',
        optionLabel: (s, v) => v == 'none' ? s.p('None', 'بدون') : '$v'.toUpperCase(),
        onChanged: (m) {
          if (reality(m) && pathGet(m, '$r.fingerprint') == null) {
            pathSet(m, '$r.fingerprint', 'chrome');
          }
        }),
    FF('$t.serverName', 'SNI', 'SNI', showIf: tls),
    FF('$t.fingerprint', 'uTLS', 'uTLS',
        kind: FK.select, options: utlsFingerprints, def: '', showIf: tls),
    FF('$t.alpn', 'ALPN', 'ALPN',
        kind: FK.multi, options: const ['h3', 'h2', 'http/1.1'], showIf: tls),
    FF('$t.echConfigList', 'ECH', 'ECH', omitEmpty: true, showIf: tls),
    FF('$t.verifyPeerCertByName', 'Accept certificate of', 'پذیرش گواهی با نام',
        omitEmpty: true, hint: 'example.com', showIf: tls),
    FF('$t.pinnedPeerCertSha256', 'Certificate SHA-256', 'SHA-256 گواهی',
        omitEmpty: true, showIf: tls),
    FF('$t.useSystemCA', 'Use system certificates', 'استفاده از گواهی‌های سیستم',
        kind: FK.toggle, omitEmpty: true, showIf: tls),
    FF('$r.serverName', 'SNI', 'SNI', showIf: reality),
    FF('$r.fingerprint', 'uTLS', 'uTLS',
        kind: FK.select, options: utlsFingerprints, def: 'chrome', showIf: reality),
    FF('$r.publicKey', 'Public key', 'کلید عمومی', required: true, showIf: reality),
    FF('$r.shortId', 'Short ID', 'Short ID', showIf: reality),
    FF('$r.spiderX', 'SpiderX', 'SpiderX', showIf: reality),
    FF('$r.mldsa65Verify', 'ML-DSA-65 verify', 'ML-DSA-65 verify',
        omitEmpty: true, showIf: reality),
  ];
}

List<FF> _sockoptFields(FMap m, List<String> dialers) {
  const p = 'streamSettings.sockopt';
  bool eyes(FMap m) => asMap(pathGet(m, '$p.happyEyeballs')).isNotEmpty;
  return [
    FF('$p.dialerProxy', 'Connect through', 'اتصال از طریق',
        kind: FK.select,
        options: ['', ...dialers.where((d) => d != m['tag'])],
        def: '',
        omitEmpty: true,
        optionLabel: (s, v) => v == '' || v == null ? s.p('Directly', 'مستقیم') : '$v'),
    if (m['protocol'] != 'freedom')
      const FF('$p.domainStrategy', 'Domain strategy', 'استراتژی دامنه',
          kind: FK.select, options: domainStrategies, def: 'AsIs'),
    const FF('$p.addressPortStrategy', 'Address / port from DNS', 'آدرس و پورت از DNS',
        kind: FK.select,
        options: [
          'none',
          'SrvPortOnly',
          'SrvAddressOnly',
          'SrvPortAndAddress',
          'TxtPortOnly',
          'TxtAddressOnly',
          'TxtPortAndAddress',
        ],
        def: 'none'),
    const FF('$p.tcpFastOpen', 'TCP Fast Open', 'TCP Fast Open',
        kind: FK.toggle, omitEmpty: true),
    const FF('$p.tcpMptcp', 'Multipath TCP', 'Multipath TCP', kind: FK.toggle, omitEmpty: true),
    const FF('$p.penetrate', 'Penetrate', 'Penetrate', kind: FK.toggle, omitEmpty: true),
    const FF('$p.interface', 'Network interface', 'کارت شبکه', omitEmpty: true, hint: 'eth0'),
    const FF('$p.mark', 'Mark', 'Mark', kind: FK.number, omitEmpty: true),
    const FF('$p.tproxy', 'TProxy', 'TProxy',
        kind: FK.select, options: ['off', 'redirect', 'tproxy'], def: 'off'),
    const FF('$p.tcpcongestion', 'Congestion control', 'کنترل ازدحام',
        kind: FK.select, options: ['', 'bbr', 'cubic', 'reno'], def: '', omitEmpty: true),
    const FF('$p.tcpKeepAliveInterval', 'Keep-alive interval (s)', 'فاصلهٔ Keep-alive (ثانیه)',
        kind: FK.number, omitEmpty: true),
    const FF('$p.tcpKeepAliveIdle', 'Keep-alive idle (s)', 'بیکاری Keep-alive (ثانیه)',
        kind: FK.number, omitEmpty: true),
    const FF('$p.tcpUserTimeout', 'TCP user timeout (ms)', 'مهلت TCP (ms)',
        kind: FK.number, omitEmpty: true),
    const FF('$p.tcpMaxSeg', 'TCP max segment', 'بیشترین قطعهٔ TCP',
        kind: FK.number, omitEmpty: true),
    const FF('$p.tcpWindowClamp', 'TCP window clamp', 'سقف پنجرهٔ TCP',
        kind: FK.number, omitEmpty: true),
    FF('$p.happyEyeballs.tryDelayMs', 'Happy Eyeballs delay (ms)', 'تأخیر Happy Eyeballs (ms)',
        kind: FK.number,
        omitEmpty: true,
        help: ('Tries IPv4 and IPv6 together; empty = off', 'IPv4 و IPv6 را با هم امتحان می‌کند؛ خالی = خاموش')),
    FF('$p.happyEyeballs.prioritizeIPv6', 'Prefer IPv6', 'اولویت IPv6',
        kind: FK.toggle, omitEmpty: true, showIf: eyes),
    FF('$p.happyEyeballs.interleave', 'Interleave', 'Interleave',
        kind: FK.number, omitEmpty: true, showIf: eyes),
    FF('$p.happyEyeballs.maxConcurrentTry', 'Tries at once', 'تلاش هم‌زمان',
        kind: FK.number, omitEmpty: true, showIf: eyes),
    const FF('$p.customSockopt', 'Custom socket options (JSON)', 'گزینه‌های دلخواه سوکت (JSON)',
        kind: FK.json, omitEmpty: true),
  ];
}

const _tcpMasks = ['fragment', 'sudoku', 'header-custom', 'xmc', 'filter'];
const _udpMasks = [
  'salamander',
  'mkcp-legacy',
  'header-custom',
  'xdns',
  'xicmp',
  'noise',
  'sudoku',
  'realm',
  'udphop',
  'filter',
];

/// Fields of a `finalmask` object at [p].
List<FF> finalMaskFields(String p) {
  List<FF> mask(List<String> types) => [
        FF('type', 'Type', 'نوع', kind: FK.select, options: types),
        const FF('settings', 'Settings (JSON)', 'تنظیمات (JSON)', kind: FK.json, omitEmpty: true),
      ];
  final q = '$p.quicParams';
  return [
    FF('$p.tcp', 'TCP masks', 'پوشش‌های TCP',
        kind: FK.items,
        omitEmpty: true,
        item: mask(_tcpMasks),
        itemLabel: (e) => '${e['type']}',
        newItem: const {'type': 'fragment'}),
    FF('$p.udp', 'UDP masks', 'پوشش‌های UDP',
        kind: FK.items,
        omitEmpty: true,
        item: mask(_udpMasks),
        itemLabel: (e) => '${e['type']}',
        newItem: const {'type': 'salamander'}),
    FF('$q.congestion', 'QUIC congestion control', 'کنترل ازدحام QUIC',
        kind: FK.select,
        options: const ['', 'bbr', 'reno', 'brutal', 'force-brutal'],
        def: '',
        omitEmpty: true),
    FF('$q.brutalUp', 'Brutal upload', 'آپلود Brutal', omitEmpty: true, hint: '50 mbps'),
    FF('$q.brutalDown', 'Brutal download', 'دانلود Brutal', omitEmpty: true, hint: '100 mbps'),
    FF('$q.udpHop.ports', 'Port hopping', 'پرش پورت', omitEmpty: true, hint: '20000-50000'),
    FF('$q.udpHop.interval', 'Hop interval (s)', 'فاصلهٔ پرش (ثانیه)',
        omitEmpty: true, hint: '5-10'),
    FF(q, 'All QUIC parameters (JSON)', 'همهٔ پارامترهای QUIC (JSON)',
        kind: FK.json, omitEmpty: true),
  ];
}

/// Sections of the outbound form for the values in [m].
List<FGroup> outboundGroups(FMap m,
    {List<String> dialers = const [], List<String> inboundTags = const [], bool openvpn = false}) {
  final protocol = '${m['protocol']}';
  final stream = _streamProtocols.contains(protocol);
  final net = pathGet(m, 'streamSettings.network');
  return [
    FGroup('Outbound', 'خروجی', Icons.call_split_rounded, [
      const FF('tag', 'Tag', 'تگ', required: true),
      FF('protocol', 'Protocol', 'پروتکل',
          kind: FK.select,
          options: [
            for (final p in outboundProtocols)
              if (p != 'openvpn' || openvpn) p
          ],
          onChanged: (m) {
            final fresh = newOutbound('${m['protocol']}');
            m['settings'] = fresh['settings'];
            final old = asMap(m['streamSettings']);
            final oldNet = old['network'];
            final fixed = fresh['streamSettings'];
            if (fixed == null) {
              m['streamSettings'] = <String, dynamic>{
                if (old['sockopt'] != null) 'sockopt': old['sockopt'],
              };
            } else if (asMap(fixed)['network'] != 'tcp' ||
                oldNet == null ||
                oldNet == 'hysteria' ||
                oldNet == 'masque') {
              m['streamSettings'] = fixed;
            }
          }),
      ..._protocolFields(m, inboundTags),
    ]),
    if (protocol == 'amneziawg')
      FGroup('Obfuscation', 'پنهان‌سازی', Icons.blur_on_rounded, _amneziaFields()),
    if (protocol == 'freedom')
      const FGroup('Fragment and noise', 'تکه‌تکه کردن و نویز', Icons.grain_rounded, _freedomTricks),
    if (stream) ...[
      FGroup('Transport', 'انتقال', Icons.swap_horiz_rounded, _transportFields(m)),
      FGroup('Security', 'امنیت', Icons.lock_outline_rounded, _securityFields(m)),
    ],
    if (_muxProtocols.contains(protocol) &&
        net != 'xhttp' &&
        isBlank(pathGet(m, 'settings.flow')))
      FGroup('Mux', 'ترکیب اتصال‌ها (Mux)', Icons.merge_rounded, [
        const FF('mux.enabled', 'Enabled', 'فعال', kind: FK.toggle),
        FF('mux.concurrency', 'Concurrency', 'تعداد هم‌زمان', kind: FK.number, def: 8, showIf: _mux),
        FF('mux.xudpConcurrency', 'xUDP concurrency', 'تعداد هم‌زمان xUDP',
            kind: FK.number, def: 16, showIf: _mux),
        FF('mux.xudpProxyUDP443', 'UDP 443', 'UDP 443',
            kind: FK.select,
            options: const ['reject', 'allow', 'skip'],
            def: 'reject',
            showIf: _mux),
      ]),
    if (protocol != 'openvpn') ...[
      if (stream || protocol == 'wireguard')
        FGroup('Masks', 'پوشش نهایی (FinalMask)', Icons.masks_outlined,
            finalMaskFields('streamSettings.finalmask')),
      FGroup('Connection', 'اتصال (Sockopt)', Icons.settings_ethernet_rounded, [
        const FF('sendThrough', 'Send through IP', 'ارسال از آی‌پی', omitEmpty: true),
        if (protocol != 'freedom')
          const FF('targetStrategy', 'Target strategy', 'استراتژی مقصد',
              kind: FK.select,
              options: ['', ...domainStrategies],
              def: '',
              omitEmpty: true),
        ..._sockoptFields(m, dialers),
      ]),
    ],
  ];
}

bool _mux(FMap m) => pathGet(m, 'mux.enabled') == true;
