import 'json.dart';
import 'xray_template.dart';

/// Edits that touch more than one section of the template. The core refuses
/// a config with a dangling balancer, outbound or observer, so renames and
/// deletions repair everything that points at the changed tag.
extension XrayEdit on XrayTemplate {
  // -------------------------------------------------------------- outbounds

  /// Points rules, balancers and chained outbounds at the new tag.
  void renameOutbound(String from, String to) {
    if (from == to || from.isEmpty) return;
    for (final r in rules) {
      if (r['outboundTag'] == from) r['outboundTag'] = to;
    }
    for (final b in balancers) {
      b['selector'] = [for (final t in asList(b['selector'])) t == from ? to : t];
      if (b['fallbackTag'] == from) b['fallbackTag'] = to;
    }
    for (final o in outbounds) {
      final sock = asMap(asMap(o['streamSettings'])['sockopt']);
      if (sock['dialerProxy'] == from) (o['streamSettings'] as Map)['sockopt']['dialerProxy'] = to;
    }
    syncObservatories();
  }

  /// Rules that would go away or lose a target with [tag].
  int rulesLosing(String tag) =>
      rules.where((r) => r['outboundTag'] == tag && isBlankTag(r['balancerTag'])).length;

  void removeOutbounds(Set<String> tags) {
    outbounds.removeWhere((o) => tags.contains(o['tag']));
    for (final o in outbounds) {
      final ss = o['streamSettings'];
      final sock = ss is Map ? ss['sockopt'] : null;
      if (sock is Map && tags.contains(sock['dialerProxy'])) sock.remove('dialerProxy');
    }
    final emptied = <String>{};
    for (final b in balancers) {
      final before = asList(b['selector']);
      final left = before.where((t) => !tags.contains(t)).toList();
      if (before.isNotEmpty && left.isEmpty) emptied.add('${b['tag']}');
      b['selector'] = left;
      if (tags.contains(b['fallbackTag'])) b.remove('fallbackTag');
    }
    _dropTargets(tags, const {});
    for (final b in emptied) {
      removeBalancer(b);
    }
    syncObservatories();
  }

  void _dropTargets(Set<String> outs, Set<String> bals) {
    rules.removeWhere((r) {
      final lost = outs.contains(r['outboundTag']) || bals.contains(r['balancerTag']);
      if (!lost) return false;
      if (outs.contains(r['outboundTag'])) r.remove('outboundTag');
      if (bals.contains(r['balancerTag'])) r.remove('balancerTag');
      return isBlankTag(r['outboundTag']) && isBlankTag(r['balancerTag']);
    });
  }

  // -------------------------------------------------------------- balancers

  static const _lb = '_bl_';

  /// The balancer a fallback tag stands for, when it is one.
  String? fallbackBalancer(Object? tag) =>
      '$tag'.startsWith(_lb) ? '$tag'.substring(_lb.length) : null;

  /// Adds or replaces a balancer. A `balancer:NAME` fallback goes through a
  /// loopback outbound, the way the panel does it.
  void putBalancer(int? index, Map<String, dynamic> b) {
    final old = index == null ? null : asStr(balancers[index]['tag']);
    final tag = '${b['tag']}';
    index == null ? balancers.add(b) : balancers[index] = b;
    if (old != null && old != tag) {
      for (final r in rules) {
        if (r['balancerTag'] == old) r['balancerTag'] = tag;
      }
      for (final x in balancers) {
        if (x['fallbackTag'] == '$_lb$old') x['fallbackTag'] = '$_lb$tag';
      }
    }
    final fb = asStr(b['fallbackTag']) ?? '';
    if (fb.isEmpty) b.remove('fallbackTag');
    if (fb.startsWith('balancer:')) b['fallbackTag'] = '$_lb${fb.substring(9)}';
    _syncLoopbacks();
    syncObservatories();
  }

  void removeBalancer(String tag) {
    balancers.removeWhere((b) => b['tag'] == tag);
    for (final b in balancers) {
      if (b['fallbackTag'] == '$_lb$tag') b.remove('fallbackTag');
    }
    _dropTargets(const {}, {tag});
    _syncLoopbacks();
    syncObservatories();
  }

  /// True when following fallbacks from [tag] comes back to it.
  bool balancerLoops(String tag) {
    final seen = <String>{};
    String? cur = tag;
    while (cur != null && seen.add(cur)) {
      final b = balancers.where((b) => b['tag'] == cur).firstOrNull;
      cur = fallbackBalancer(b?['fallbackTag']);
      if (cur == tag) return true;
    }
    return false;
  }

  /// One loopback outbound + rule for each balancer used as a fallback.
  void _syncLoopbacks() {
    final needed = {
      for (final b in balancers)
        if (fallbackBalancer(b['fallbackTag']) case final t?) t
    };
    bool isLoop(Object? t) => '$t'.startsWith(_lb);
    outbounds.removeWhere(
        (o) => isLoop(o['tag']) && !needed.contains('${o['tag']}'.substring(_lb.length)));
    rules.removeWhere((r) => asList(r['inboundTag']).any(isLoop));
    for (final t in needed) {
      if (!outbounds.any((o) => o['tag'] == '$_lb$t')) {
        outbounds.add({
          'tag': '$_lb$t',
          'protocol': 'loopback',
          'settings': {'inboundTag': '$_lb$t'},
        });
      }
      // Ahead of the rules without an inbound, or one of them would catch it.
      final at = rules.indexWhere((r) => asList(r['inboundTag']).isEmpty);
      rules.insert(at < 0 ? rules.length : at, {
        'type': 'field',
        'inboundTag': ['$_lb$t'],
        'balancerTag': t,
      });
    }
  }

  static bool _needsBurst(Map<String, dynamic> b) {
    final type = asStr(asMap(b['strategy'])['type']) ?? 'random';
    return type == 'leastLoad' || (type != 'leastPing' && !isBlankTag(b['fallbackTag']));
  }

  /// Keeps the observer the balancers need and removes the other one.
  void syncObservatories() {
    final ping = balancers.where((b) => asMap(b['strategy'])['type'] == 'leastPing');
    final burst = balancers.where(_needsBurst);
    List<String> subjects(Iterable<Map<String, dynamic>> l) =>
        {for (final b in l) for (final t in asList(b['selector'])) '$t'}.toList();
    if (burst.isNotEmpty) {
      root.remove('observatory');
      final o = asMap(root['burstObservatory'] ?? defaultBurstObservatory);
      o['subjectSelector'] = subjects([...burst, ...ping]);
      root['burstObservatory'] = o;
    } else {
      root.remove('burstObservatory');
      if (ping.isEmpty) {
        root.remove('observatory');
      } else {
        final o = asMap(root['observatory'] ?? defaultObservatory);
        o['subjectSelector'] = subjects(ping);
        root['observatory'] = o;
      }
    }
  }

  // ----------------------------------------------------------- quick routing

  /// Values of [key] over all rules that send to [tag].
  List<String> quickRule(String tag, String key) => [
        for (final r in rules)
          if (r['outboundTag'] == tag && r[key] is List) ...asList(r[key]).map((e) => '$e'),
      ];

  /// Puts [values] into the first rule for [tag] + [key] and drops the rest.
  void setQuickRule(String tag, String key, List<String> values) {
    var done = values.isEmpty;
    rules.removeWhere((r) {
      if (r['outboundTag'] != tag || !r.containsKey(key)) return false;
      if (done) return true;
      r[key] = values;
      done = true;
      return false;
    });
    if (!done) rules.add({'type': 'field', 'outboundTag': tag, key: values});
  }

  /// Adds [outbound] when a rule needs it; removes it when none does.
  void syncOutbound(Map<String, dynamic> outbound) {
    final tag = outbound['tag'];
    final used = rulesUsing('$tag') > 0;
    final i = outbounds.indexWhere((o) => o['tag'] == tag);
    if (used && i < 0) outbounds.add(deepCopy(outbound));
    if (!used && i > 0) outbounds.removeAt(i);
  }
}

bool isBlankTag(Object? v) => v == null || '$v'.isEmpty;

const defaultObservatory = {
  'subjectSelector': <String>[],
  'probeURL': 'https://www.google.com/generate_204',
  'probeInterval': '1m',
  'enableConcurrency': true,
};

const defaultBurstObservatory = {
  'subjectSelector': <String>[],
  'pingConfig': {
    'destination': 'https://www.google.com/generate_204',
    'interval': '1m',
    'connectivity': '',
    'timeout': '5s',
    'sampling': 2,
    'httpMethod': 'HEAD',
  },
};

const ipv4Outbound = {
  'tag': 'IPv4',
  'protocol': 'freedom',
  'streamSettings': {
    'sockopt': {'domainStrategy': 'UseIPv4'}
  },
};
const blockedOutbound = {'tag': 'blocked', 'protocol': 'blackhole', 'settings': <String, dynamic>{}};
const directOutbound = {'tag': 'direct', 'protocol': 'freedom', 'settings': <String, dynamic>{}};

// ------------------------------------------------------------------ basics

bool _isDirect(Map<String, dynamic> o) =>
    o['tag'] == 'direct' && '${o['protocol']}'.toLowerCase() == 'freedom';

/// The general options as one flat map for the form.
Map<String, dynamic> basicsOf(XrayTemplate t, {String testUrl = ''}) {
  final direct = t.outbounds.where(_isDirect).firstOrNull ?? const <String, dynamic>{};
  final sock = asMap(asMap(direct['streamSettings'])['sockopt']);
  final legacy = asMap(direct['settings']);
  final eyes = asMap(sock['happyEyeballs']);
  final log = asMap(t.root['log']);
  final policy = asMap(t.root['policy']);
  final sys = asMap(policy['system']);
  final lvl = asMap(asMap(policy['levels'])['0']);
  final metrics = asMap(t.root['metrics']);
  return {
    'defaultOutbound': t.outboundTags.firstOrNull ?? 'direct',
    'freedom': sock['domainStrategy'] ?? direct['targetStrategy'] ?? legacy['domainStrategy'] ?? 'AsIs',
    'eyes': eyes.isNotEmpty,
    'eyesDelay': eyes['tryDelayMs'] ?? 250,
    'eyesV6': eyes['prioritizeIPv6'] == true,
    'routing': t.domainStrategy,
    'script': asStr(t.routing['script']) ?? '',
    'testUrl': testUrl,
    for (final k in _stats) k: sys[k] == true,
    'metricsListen': metrics['listen'] ?? '',
    'metricsTag': metrics['tag'] ?? '',
    'connIdle': lvl['connIdle'],
    'bufferSize': lvl['bufferSize'],
    'logLevel': log['loglevel'] ?? 'warning',
    'access': log['access'] ?? '',
    'error': log['error'] ?? '',
    'mask': log['maskAddress'] ?? '',
    'dnsLog': log['dnsLog'] == true,
    'bittorrent': t.quickRule('blocked', 'protocol').contains('bittorrent'),
    'blockIp': t.quickRule('blocked', 'ip'),
    'blockDomain': t.quickRule('blocked', 'domain'),
    'directIp': t.quickRule('direct', 'ip'),
    'directDomain': t.quickRule('direct', 'domain'),
    'ipv4Domain': t.quickRule('IPv4', 'domain'),
    'warpDomain': t.quickRule('warp', 'domain'),
  };
}

const _stats = [
  'statsInboundUplink',
  'statsInboundDownlink',
  'statsOutboundUplink',
  'statsOutboundDownlink',
];

/// Writes what changed between [old] and [m] (both from [basicsOf]).
void applyBasics(XrayTemplate t, Map<String, dynamic> old, Map<String, dynamic> m) {
  bool changed(String k) => '${old[k]}' != '${m[k]}';
  List<String> list(String k) => [for (final e in asList(m[k])) '$e'];

  if (changed('freedom') || changed('eyes') || changed('eyesDelay') || changed('eyesV6')) {
    if (!t.outbounds.any(_isDirect) && !t.outboundTags.contains('direct')) {
      t.outbounds.add(deepCopy(directOutbound));
    }
    final o = t.outbounds.where(_isDirect).firstOrNull;
    if (o != null) {
      o.remove('targetStrategy');
      o['settings'] = asMap(o['settings'])
        ..remove('domainStrategy')
        ..remove('targetStrategy');
      final ss = asMap(o['streamSettings']);
      final sock = asMap(ss['sockopt']);
      m['freedom'] == 'AsIs'
          ? sock.remove('domainStrategy')
          : sock['domainStrategy'] = m['freedom'];
      if (m['eyes'] == true) {
        sock['happyEyeballs'] = {
          'interleave': 1,
          'maxConcurrentTry': 4,
          ...asMap(sock['happyEyeballs']),
          'tryDelayMs': m['eyesDelay'],
          'prioritizeIPv6': m['eyesV6'],
        };
      } else {
        sock.remove('happyEyeballs');
      }
      sock.isEmpty ? ss.remove('sockopt') : ss['sockopt'] = sock;
      ss.isEmpty ? o.remove('streamSettings') : o['streamSettings'] = ss;
    }
  }
  if (changed('routing')) t.domainStrategy = '${m['routing']}';
  if (changed('script')) {
    isBlankTag(m['script']) ? t.routing.remove('script') : t.routing['script'] = m['script'];
  }

  final policy = asMap(t.root['policy']);
  final sys = asMap(policy['system']);
  for (final k in _stats) {
    if (changed(k)) sys[k] = m[k];
  }
  if (sys.isNotEmpty) policy['system'] = sys;
  final levels = asMap(policy['levels']);
  final lvl = asMap(levels['0']);
  for (final k in ['connIdle', 'bufferSize']) {
    if (changed(k)) m[k] == null ? lvl.remove(k) : lvl[k] = m[k];
  }
  if (lvl.isNotEmpty || levels.isNotEmpty) {
    levels['0'] = lvl;
    policy['levels'] = levels;
  }
  if (policy.isNotEmpty) t.root['policy'] = policy;

  if (changed('metricsListen') || changed('metricsTag')) {
    final x = asMap(t.root['metrics']);
    for (final (k, v) in [('listen', m['metricsListen']), ('tag', m['metricsTag'])]) {
      isBlankTag(v) ? x.remove(k) : x[k] = '$v'.trim();
    }
    if (x.isEmpty) {
      t.root.remove('metrics');
    } else {
      t.root['metrics'] = x;
      // The metrics page is empty without a stats section.
      t.root['stats'] ??= <String, dynamic>{};
    }
  }

  final log = asMap(t.root['log']);
  void logKey(String from, String to) {
    if (!changed(from)) return;
    isBlankTag(m[from]) ? log.remove(to) : log[to] = m[from];
  }

  logKey('logLevel', 'loglevel');
  logKey('access', 'access');
  logKey('error', 'error');
  logKey('mask', 'maskAddress');
  if (changed('dnsLog')) log['dnsLog'] = m['dnsLog'];
  t.root['log'] = log;

  if (changed('bittorrent')) {
    final p = t.quickRule('blocked', 'protocol').where((e) => e != 'bittorrent');
    t.setQuickRule('blocked', 'protocol', [...p, if (m['bittorrent'] == true) 'bittorrent']);
  }
  for (final (k, tag, prop) in [
    ('blockIp', 'blocked', 'ip'),
    ('blockDomain', 'blocked', 'domain'),
    ('directIp', 'direct', 'ip'),
    ('directDomain', 'direct', 'domain'),
    ('ipv4Domain', 'IPv4', 'domain'),
    ('warpDomain', 'warp', 'domain'),
  ]) {
    if (changed(k)) t.setQuickRule(tag, prop, list(k));
  }
  if (changed('bittorrent') || changed('blockIp') || changed('blockDomain')) {
    if (t.rulesUsing('blocked') > 0) t.syncOutbound(blockedOutbound);
  }
  if ((changed('directIp') || changed('directDomain')) && t.rulesUsing('direct') > 0) {
    t.syncOutbound(directOutbound);
  }
  if (changed('ipv4Domain')) t.syncOutbound(ipv4Outbound);

  if (changed('defaultOutbound')) {
    final i = t.outbounds.indexWhere((o) => o['tag'] == m['defaultOutbound']);
    if (i > 0) t.outbounds.insert(0, t.outbounds.removeAt(i));
  }
}

// --------------------------------------------------------------------- DNS

/// DNS and FakeDNS as a form map; plain server strings become maps.
Map<String, dynamic> dnsOf(XrayTemplate t) {
  final on = t.root['dns'] is Map;
  final d = on ? asMap(t.root['dns']) : <String, dynamic>{};
  final fake = t.root['fakedns'];
  return deepCopy({
    'enabled': on,
    'tag': 'dns_inbound',
    'queryStrategy': 'UseIP',
    ...d,
    'servers': [
      for (final x in asList(d['servers']))
        if (x is Map)
          {
            ...x,
            if (x['expectedIPs'] == null && x['expectIPs'] != null) 'expectedIPs': x['expectIPs'],
          }
        else
          {'address': '$x'},
    ],
    'hosts': {
      for (final e in asMap(d['hosts']).entries)
        e.key: e.value is List ? (e.value as List).join(', ') : '${e.value}',
    },
    'fakedns': fake is Map ? [fake] : asList(fake),
  });
}

void applyDns(XrayTemplate t, Map<String, dynamic> form) {
  final m = deepCopy(form);
  if (m.remove('enabled') != true) {
    t.root
      ..remove('dns')
      ..remove('fakedns');
    return;
  }
  final fake = asList(m.remove('fakedns'));
  fake.isEmpty ? t.root.remove('fakedns') : t.root['fakedns'] = fake;
  m['servers'] = [
    for (final x in asList(m['servers']))
      if (x is Map)
        x.length == 1 ? x['address'] : (x..remove('expectIPs'))
      else
        x
  ];
  final hosts = asMap(m['hosts']);
  if (hosts.isEmpty) {
    m.remove('hosts');
  } else {
    m['hosts'] = {
      for (final e in hosts.entries)
        e.key: '${e.value}'.contains(',')
            ? [for (final v in '${e.value}'.split(',')) if (v.trim().isNotEmpty) v.trim()]
            : '${e.value}',
    };
  }
  t.root['dns'] = m;
}
