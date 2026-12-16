import 'dart:convert';
import 'dart:math' as math;

import 'package:xui_manager/api/http.dart';
import 'package:xui_manager/api/panel_api.dart';
import 'package:xui_manager/models/models.dart';
import 'package:xui_manager/utils/inbound_defaults.dart';
import 'package:xui_manager/utils/json.dart';

/// In-memory 3X-UI 3.x panel with realistic data for UI tests.
class FakeApi extends PanelApi {
  FakeApi(super.config);

  int _tick = 0;
  final saved = <Map<String, dynamic>>[];

  /// Routes this fake panel answers 404 for, to act like an older 3x-ui
  /// release (e.g. v3.12 has no `nodes/overview` and no inbound move).
  final missing = <String>{};

  @override
  UserFormKind get userFormKind => UserFormKind.xuiV3;
  @override
  bool get supportsMultiInbound => true;
  @override
  bool get canManageInbounds => true;
  @override
  bool get hasPanelSettings => true;
  @override
  bool get canAttachClients => true;
  @override
  Future<List<String>> groups() async => ['family', 'vip'];
  @override
  Future<List<String>> groupEmails(String group) async => ['alice', 'bob'];
  @override
  Future<int> attachClients(int inboundId, List<String> emails) async => emails.length;

  @override
  Future<void> login() async {}

  int _statusTick = 0;

  @override
  Future<ServerStats> status() async {
    final t = _statusTick++;
    final wave = math.sin(t / 2.5);
    return ServerStats(
      cpu: 23.4 + wave * 9 + (t % 7 == 0 ? 25 : 0),
      cpuCores: 2,
      logicalCores: 2,
      cpuMhz: 2200,
      memUsed: 1900000000 + (wave * 60000000).round(),
      memTotal: 4000000000,
      swapUsed: 0,
      swapTotal: 0,
      diskUsed: 21000000000,
      diskTotal: 52000000000,
      uptime: 263513 + t * 2,
      netUpSpeed: 1250000 + (wave * 600000).round() + (t % 9 == 0 ? 3000000 : 0),
      netDownSpeed: 8400000 + (math.cos(t / 3) * 3000000).round(),
      netSent: 912000000000,
      netRecv: 4400000000000,
      coreState: 'running',
      coreVersion: '26.9.9',
      panelVersion: '3.8.5',
      tcpCount: 270 + (wave * 20).round(),
      udpCount: 31,
      loads: const [0.42, 0.51, 0.47],
      ipv4: '203.0.113.10',
      appMem: 169070000,
      appThreads: 57,
      appUptime: 57600,
    );
  }

  static final _inbounds = [
    const InboundInfo(id: 3, tag: 'inbound-2542', remark: 'DE WS', protocol: 'vless', port: 2542, network: 'ws', security: 'tls', up: 17410966013, down: 247009967247, total: 0, clientCount: 12),
    const InboundInfo(id: 6, tag: 'inbound-3103', remark: 'NL xHTTP CDN with a very long remark name', protocol: 'vless', port: 3103, network: 'xhttp', security: 'tls', up: 5100000000, down: 91000000000, total: 536870912000, clientCount: 31, raw: {'nodeId': 1}),
    const InboundInfo(id: 21, tag: 'inbound-8442', remark: 'Reality', protocol: 'vless', port: 8442, network: 'tcp', security: 'reality', up: 1200000000, down: 33000000000, total: 0, clientCount: 4, enabled: false),
    const InboundInfo(id: 30, tag: 'inbound-8388', remark: 'SS 2022', protocol: 'shadowsocks', port: 8388, network: 'tcp', security: 'none', up: 0, down: 0, total: 0, clientCount: 0),
  ];

  @override
  Future<List<InboundInfo>> inbounds() async => _inbounds;

  @override
  Future<List<PanelUser>> users() async {
    _tick++;
    final now = DateTime.now();
    PanelUser u(String name, UserStatus st, int up, int down, int total,
            {DateTime? exp, int? after, bool online = false, String? note, List<int> ibs = const [3, 6]}) =>
        PanelUser(
          key: 'c:$name',
          name: name,
          enabled: st != UserStatus.disabled,
          status: st,
          up: up + (online ? _tick * 2500000 : 0),
          down: down + (online ? _tick * 19000000 : 0),
          total: total,
          expiry: exp,
          expiryDaysAfterFirstUse: after,
          online: online,
          subUrl: 'https://sub.example.com:2096/sub/abc$name',
          links: ['vless://00000000-0000-4000-8000-000000000000@edge.example.com:2542?type=ws&security=tls#$name'],
          note: note,
          limitIp: 2,
          inboundId: ibs.first,
          inboundName: 'DE WS, NL xHTTP CDN',
          protocol: 'vless',
          raw: {
            'email': name,
            'uuid': '00000000-0000-4000-8000-000000000000',
            'subId': 'abc$name',
            'inboundIds': ibs,
            'limitHwid': 1,
            'tgId': 0,
            'reset': 30,
            'trafficReset': 'monthly',
            'trafficResetDay': 1,
            'group': 'vip',
          },
        );
    return [
      u('alice', UserStatus.active, 2764659298, 33453748039, 53687091200,
          exp: now.add(const Duration(days: 23)), online: true, note: 'Admin'),
      u('customer-with-a-very-long-email-name@example.com', UserStatus.active, 1200000000,
          9800000000, 10737418240, exp: now.add(const Duration(hours: 20)), online: true),
      u('bob', UserStatus.limited, 5000000000, 48687091200, 53687091200,
          exp: now.add(const Duration(days: 5))),
      u('carol', UserStatus.expired, 100000000, 900000000, 0,
          exp: now.subtract(const Duration(days: 2))),
      u('DNS', UserStatus.active, 0, 0, 0, after: 30),
      u('dave', UserStatus.disabled, 3000000, 90000000, 21474836480),
    ];
  }

  @override
  Future<List<String>?> fetchLinks(PanelUser user) async => null;

  @override
  Future<void> createUser(UserDraft draft) async {}
  @override
  Future<void> updateUser(PanelUser user, UserDraft draft) async {}
  @override
  Future<void> setEnabled(PanelUser user, bool enabled) async {}
  @override
  Future<void> deleteUser(PanelUser user) async {}
  @override
  Future<void> resetTraffic(PanelUser user) async {}
  @override
  Future<void> restartCore() async {}

  @override
  Future<Map<String, dynamic>> rawInbound(int id) async {
    final m = InboundDefaults.newInbound(v3: true);
    m['id'] = id;
    m['port'] = 8442;
    // 31+ are the non-vless protocols, one per id.
    const others = ['hysteria', 'wireguard', 'mixed', 'tuic'];
    if (id > 30 && id - 31 < others.length) {
      final p = others[id - 31];
      m['protocol'] = p;
      m['remark'] = InboundDefaults.protocolLabel(p);
      m['settings'] = InboundDefaults.settingsFor(p);
      m['streamSettings'] = InboundDefaults.streamFor(p, asMap(m['streamSettings']));
      return m;
    }
    m['remark'] = 'Reality';
    InboundDefaults.setSecurity(m['streamSettings'] as Map<String, dynamic>, 'reality', v3: true);
    return m;
  }

  @override
  Future<int?> saveInbound(Map<String, dynamic> inbound, {int? id}) async {
    saved.add(inbound);
    return id ?? 99;
  }

  @override
  bool get renamedProtocols => true;

  @override
  bool get fallbacksApi => true;

  @override
  bool get v3Protocols => true;

  @override
  Future<List<Map<String, String>>> newVlessEnc() async => [
        {'id': 'x25519', 'label': 'X25519', 'decryption': 'mlkem.native.600s.dec', 'encryption': 'mlkem.native.0rtt.enc'},
      ];

  @override
  Future<(String, String)> newMldsa65() async => ('seed', 'verify');

  @override
  Future<List<Map<String, dynamic>>> inboundFallbacks(int id) async => [
        {'childId': 3, 'name': '', 'alpn': '', 'path': '/ws', 'dest': '', 'xver': 0},
      ];

  @override
  Future<void> saveInboundFallbacks(int id, List<Map<String, dynamic>> rows) async {}

  @override
  Future<(String, String)> newRealityKeys() async => ('priv-key', 'pub-key');

  @override
  Future<Map<String, dynamic>> panelSettings() async => {
        'webListen': '',
        'webDomain': '',
        'webPort': 2053,
        'webBasePath': '/y4WKNZ42jE0bvLe0bG/',
        'sessionMaxAge': 360,
        'expireDiff': 3,
        'trafficDiff': 2,
        'restartXrayOnClientDisable': true,
        'remarkTemplate': '{{INBOUND_REMARK}}-{{EMAIL}}',
        'tgBotEnable': true,
        'tgBotToken': '',
        'hasTgBotToken': true,
        'tgBotChatId': '123456',
        'subEnable': true,
        'subPort': 2096,
        'subPath': '/sub/demo/',
        'subAnnounce': 'Welcome 👋\nSupport: @support',
        'subJsonEnable': false,
        'subHappAutoDetect': false,
        'twoFactorEnable': false,
        'smtpEnable': false,
        'ldapEnable': false,
      };

  @override
  Future<String> xrayConfig() async => xray;

  String xray = jsonEncode({
    'log': {'loglevel': 'warning'},
    'inbounds': [
      {'tag': 'api', 'listen': '127.0.0.1', 'port': 62789, 'protocol': 'tunnel'}
    ],
    'outbounds': [
      {'tag': 'direct', 'protocol': 'freedom', 'settings': {'domainStrategy': 'AsIs'}},
      {'tag': 'blocked', 'protocol': 'blackhole', 'settings': {}},
      {
        'tag': 'warp',
        'protocol': 'wireguard',
        'settings': {
          'secretKey': 'x',
          'address': ['172.16.0.2/32'],
          'peers': [
            {'publicKey': 'y', 'endpoint': 'engage.cloudflareclient.com:2408'}
          ],
        },
      },
      {
        'tag': 'Germany-Reality-exit-node-with-long-name',
        'protocol': 'vless',
        'settings': {
          'vnext': [
            {
              'address': 'de.example.com',
              'port': 443,
              'users': [
                {
                  'id': '00000000-0000-4000-8000-000000000000',
                  'encryption': 'none',
                  'flow': 'xtls-rprx-vision'
                }
              ],
            }
          ],
        },
        'streamSettings': {'network': 'tcp', 'security': 'reality'},
      },
    ],
    'routing': {
      'domainStrategy': 'IPIfNonMatch',
      'rules': [
        {'type': 'field', 'inboundTag': ['api'], 'outboundTag': 'api'},
        {'type': 'field', 'outboundTag': 'blocked', 'ip': ['geoip:private']},
        {'type': 'field', 'outboundTag': 'blocked', 'protocol': ['bittorrent']},
        {
          'type': 'field',
          'outboundTag': 'warp',
          'domain': ['geosite:openai', 'geosite:google-gemini', 'domain:claude.ai', 'domain:spotify.com'],
        },
        {
          'type': 'field',
          'outboundTag': 'direct',
          'domain': ['geosite:category-ir'],
          'ip': ['geoip:ir'],
        },
      ],
    },
  });

  @override
  bool get isV3 => true;

  /// Paths the glass screens called, for checks.
  final calls = <String>[];

  static final _now = DateTime(2026, 12, 16, 12).millisecondsSinceEpoch;

  Map<String, dynamic> _overview() => {
          'fleet': {'clientCount': 120, 'onlineCount': 34},
          'master': {'counts': {}},
          'nodes': [
            {
              'id': 1,
              'guid': 'g1',
              'name': 'Frankfurt',
              'address': 'fra.example.com',
              'port': 2053,
              'scheme': 'https',
              'enable': true,
              'status': 'online',
              'latencyMs': 42,
              'cpuPct': 12.5,
              'memPct': 48.0,
              'clientCount': 80,
              'onlineCount': 21,
              'xrayVersion': '25.12.8',
              'panelVersion': '3.12.0',
              'uptimeSecs': 864000,
            },
            {
              'id': 2,
              'guid': 'g2',
              'name': 'Istanbul',
              'address': 'ist.example.com',
              'port': 2053,
              'scheme': 'https',
              'enable': true,
              'status': 'offline',
              'clientCount': 40,
            },
          ],
        };

  @override
  Future<dynamic> raw(String method, String path,
      {Object? json,
      Map<String, Object>? form,
      Map<String, String>? query,
      Upload? upload,
      Duration? timeout}) async {
    calls.add('$method $path');
    if (missing.contains(path)) throw NotFoundException(path);
    if (method != 'GET' && !path.endsWith('/list') && !path.endsWith('overview')) return null;
    switch (path) {
      case '/panel/api/hosts/list':
        return [
          {
            'groupId': 1,
            'remark': 'CDN Germany',
            'hosts': ['cdn.example.com', 'cdn2.example.com'],
            'port': 443,
            'security': 'tls',
            'snis': ['cdn.example.com'],
            'inboundIds': [21, 22],
            'tags': ['de'],
          },
          {
            'groupId': 2,
            'remark': 'Direct IP',
            'hosts': ['203.0.113.7'],
            'port': 0,
            'security': 'same',
            'inboundIds': [21],
            'isHidden': true,
          },
        ];
      case '/panel/api/clients/groups':
        return [
          {'name': 'family', 'clientCount': 4, 'trafficUsed': 52 * 1073741824, 'hostGroupIds': [1]},
          {'name': 'vip', 'clientCount': 0, 'up': 0, 'down': 0},
        ];
      case '/panel/api/nodes/overview':
        return _overview();
      case '/panel/api/nodes/list':
        // Same rows as the overview (v3.12 has only this route).
        return _overview()['nodes'];
      case '/panel/api/setting/apiTokens':
        return [
          {'id': 1, 'name': 'telegram-bot', 'scope': 'admin', 'enabled': true, 'createdAt': 1790000000, 'expiresAt': 0},
          {'id': 2, 'name': 'grafana', 'scope': 'monitor', 'enabled': true, 'createdAt': 1792000000, 'expiresAt': _now + 86400000 * 30},
          {'id': 3, 'name': 'old-script', 'scope': 'node-sync', 'enabled': false, 'createdAt': 1780000000, 'expiresAt': _now - 86400000},
        ];
      case '/panel/api/sub-balancers':
        return [
          {
            'id': 1,
            'remark': 'auto-fastest',
            'strategy': 'leastPing',
            'inboundIds': [21, 22],
            'sortOrder': 1,
            'enabled': true,
            'problems': [],
          },
          {
            'id': 2,
            'remark': 'weighted',
            'strategy': 'leastLoad',
            'inboundIds': [21, 31],
            'memberWeights': {'21': 2.0},
            'sortOrder': 2,
            'enabled': true,
            'problems': [
              {'code': 'json_incapable_protocol', 'inboundIds': [31], 'detail': 'hysteria'}
            ],
          },
        ];
      case '/panel/api/realityWatch/list':
        return [
          {
            'inboundId': 21,
            'target': 'www.microsoft.com:443',
            'ok': true,
            'latencyMs': 180,
            'auto': true,
            'spares': ['www.apple.com:443', 'dl.google.com:443'],
            'checkedAt': 1793000000,
            'events': [
              {'at': 1792000000, 'from': 'old.example.com:443', 'to': 'www.microsoft.com:443', 'reason': 'TLS handshake failed: EOF'}
            ],
          },
          {
            'inboundId': 22,
            'target': 'dead.example.com:443',
            'ok': false,
            'reason': 'timeout',
            'auto': false,
            'spares': [],
            'checkedAt': 1793000000,
          },
        ];
      case '/panel/api/inbounds/allLinks':
        return ['vless://00000000-0000-4000-8000-000000000000@de.example.com:443#alice'];
    }
    return null;
  }

  @override
  Future<void> saveXrayConfig(String json) async => xray = json;

  @override
  void dispose() {}
}
