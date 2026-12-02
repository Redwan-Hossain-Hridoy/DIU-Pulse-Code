/// CR-09.3 / CR-09.4 – one set of link rules for the whole app: the
/// Registration link, description links, organizer page links and the video
/// link. The database checks the same rules (`is_safe_link`, table
/// link_tlds), so a link the app accepts is never refused when saving.
library;

/// The result of [LinkRules.check].
class LinkCheck {
  const LinkCheck._(this.url, this.error, {this.insecure = false});

  /// The cleaned, complete link (null when refused or empty).
  final String? url;

  /// Why the link was refused (null when accepted or empty).
  final String? error;

  /// CR-09.3.5 – an http:// link is accepted with a note.
  final bool insecure;

  bool get ok => url != null;
  bool get isEmpty => url == null && error == null;

  static const empty = LinkCheck._(null, null);
}

class LinkRules {
  LinkRules._();

  /// CR-09.3.6.
  static const notALink = "This doesn't look like a web link. Example: forms.gle/abc or https://example.com";

  /// CR-09.3.5.
  static const insecureNote = 'This link is not secure (http).';

  /// The database allows at most 2,000 characters for any link.
  static const maxLength = 2000;

  static const _unsafeSchemes = {
    'javascript', 'data', 'file', 'intent', 'content', 'vbscript', 'about', 'blob', 'chrome', 'market', 'ftp',
  };

  /// CR-09.3.3 – tracking parts removed from every link (`si` only on
  /// YouTube, where it is a share tracker).
  static const _trackingKeys = {'fbclid', 'gclid', 'mibextid', 'igsh', 'igshid'};

  /// Checks and cleans a link typed or pasted in any common form
  /// (CR-09.3.1–CR-09.3.3, CR-09.3.6, CR-09.3.7). An empty text is neither
  /// accepted nor refused ([LinkCheck.isEmpty]).
  static LinkCheck check(String? input, {int? maxChars}) {
    var v = (input ?? '').trim();
    if (v.isEmpty) return LinkCheck.empty;
    if (RegExp(r'[\s\u0000-\u001F\u007F]').hasMatch(v)) return const LinkCheck._(null, notALink);

    // Scheme: only http and https; add https:// when there is none.
    final withScheme = RegExp(r'^([A-Za-z][A-Za-z0-9+.\-]*)://').firstMatch(v);
    if (withScheme != null) {
      final scheme = withScheme[1]!.toLowerCase();
      if (scheme != 'http' && scheme != 'https') return const LinkCheck._(null, notALink);
      v = '$scheme://${v.substring(withScheme.end)}';
    } else {
      final bare = RegExp(r'^([A-Za-z][A-Za-z0-9+.\-]*):').firstMatch(v);
      if (bare != null && _unsafeSchemes.contains(bare[1]!.toLowerCase())) {
        return const LinkCheck._(null, notALink);
      }
      if (v.startsWith('//')) v = v.substring(2);
      v = 'https://$v';
    }

    final m = RegExp(r'^(https?)://([^/?#]*)([^?#]*)(\?[^#]*)?(#.*)?$').firstMatch(v);
    if (m == null) return const LinkCheck._(null, notALink);
    final scheme = m[1]!;
    var authority = m[2]!;
    final path = m[3] ?? '';
    final query = m[4];
    final fragment = m[5] ?? '';

    final at = authority.lastIndexOf('@');
    final userInfo = at >= 0 ? authority.substring(0, at + 1) : '';
    var hostPort = at >= 0 ? authority.substring(at + 1) : authority;
    final colon = hostPort.lastIndexOf(':');
    var port = '';
    if (colon >= 0 && !hostPort.startsWith('[')) {
      port = hostPort.substring(colon);
      if (!RegExp(r'^:\d{1,5}$').hasMatch(port)) return const LinkCheck._(null, notALink);
      hostPort = hostPort.substring(0, colon);
    }
    final host = hostPort.toLowerCase().replaceAll(RegExp(r'\.$'), '');
    if (!hostIsPublic(host)) return const LinkCheck._(null, notALink);
    authority = '$userInfo$host$port';

    final cleanQuery = _stripTracking(query, host);
    final url = '$scheme://$authority$path$cleanQuery$fragment';
    final limit = maxChars ?? maxLength;
    if (url.length > limit) return LinkCheck._(null, 'This link is too long (at most $limit characters).');
    return LinkCheck._(url, null, insecure: scheme == 'http');
  }

  /// The cleaned link, or null.
  static String? clean(String? input) => check(input).url;

  /// CR-09.3.6 / CR-09.3.7 – a host on the public internet with a real
  /// top-level domain (or a public IPv4 address). Mirrors the database's
  /// `is_private_host` and `is_safe_link`.
  static bool hostIsPublic(String host) {
    final h = host.toLowerCase();
    if (h.isEmpty || isPrivateHost(h)) return false;
    if (RegExp(r'^\d{1,3}(\.\d{1,3}){3}$').hasMatch(h)) return true;
    if (!RegExp(r'^([a-z0-9]([a-z0-9-]*[a-z0-9])?\.)+[a-z0-9-]{2,}$').hasMatch(h)) return false;
    return tlds.contains(h.substring(h.lastIndexOf('.') + 1));
  }

  static bool isPrivateHost(String h) =>
      h.isEmpty ||
      h == 'localhost' ||
      h.endsWith('.localhost') ||
      h.endsWith('.local') ||
      h.endsWith('.internal') ||
      RegExp(r'^(0|10|127)\.').hasMatch(h) ||
      h.startsWith('169.254.') ||
      h.startsWith('192.168.') ||
      RegExp(r'^172\.(1[6-9]|2[0-9]|3[01])\.').hasMatch(h) ||
      RegExp(r'^100\.(6[4-9]|[7-9][0-9]|1[01][0-9]|12[0-7])\.').hasMatch(h) ||
      h.startsWith('[');

  /// Same as the database's `is_safe_link`: a complete, cleaned link.
  static bool isSafe(String url) {
    final c = check(url);
    return c.ok && c.url == url.trim() && RegExp(r'^https?://', caseSensitive: false).hasMatch(url.trim());
  }

  static String _stripTracking(String? query, String host) {
    if (query == null || query.length <= 1) return '';
    final youtube = host == 'youtu.be' || host.endsWith('youtube.com') || host.endsWith('youtube-nocookie.com');
    final kept = <String>[];
    for (final part in query.substring(1).split('&')) {
      if (part.isEmpty) continue;
      final key = Uri.decodeQueryComponent(part.split('=').first).toLowerCase();
      if (key.startsWith('utm_') || _trackingKeys.contains(key) || (youtube && key == 'si')) continue;
      kept.add(part);
    }
    return kept.isEmpty ? '' : '?${kept.join('&')}';
  }

  /// CR-09.4.2 – domain and path, at most 40 characters, then "…".
  static String shortLabel(String url, {int max = 40}) {
    var s = url.replaceFirst(RegExp(r'^https?://', caseSensitive: false), '').replaceFirst(RegExp(r'^www\.'), '');
    if (s.endsWith('/')) s = s.substring(0, s.length - 1);
    final chars = s.runes.toList();
    return chars.length <= max ? s : '${String.fromCharCodes(chars.take(max))}…';
  }

  /// Host of a cleaned link, without "www.".
  static String hostOf(String url) {
    final m = RegExp(r'^https?://(?:[^/@?#]*@)?([^/:?#]+)', caseSensitive: false).firstMatch(url);
    return (m?[1] ?? '').toLowerCase().replaceFirst(RegExp(r'^www\.'), '');
  }

  /// IANA list of top-level domains (ASCII), the same as table link_tlds.
  static const Set<String> tlds = {
  'aaa', 'aarp', 'abb', 'abbott', 'abbvie', 'abc', 'able', 'abogado', 'abudhabi', 'ac',
  'academy', 'accenture', 'accountant', 'accountants', 'aco', 'actor', 'ad', 'ads', 'adult', 'ae',
  'aeg', 'aero', 'aetna', 'af', 'afl', 'africa', 'ag', 'agakhan', 'agency', 'ai',
  'aig', 'airbus', 'airforce', 'airtel', 'akdn', 'al', 'alibaba', 'alipay', 'allfinanz', 'allstate',
  'ally', 'alsace', 'alstom', 'am', 'amazon', 'americanexpress', 'americanfamily', 'amex', 'amfam', 'amica',
  'amsterdam', 'analytics', 'android', 'anquan', 'anz', 'ao', 'aol', 'apartments', 'app', 'apple',
  'aq', 'aquarelle', 'ar', 'arab', 'aramco', 'archi', 'army', 'arpa', 'art', 'arte',
  'as', 'asda', 'asia', 'associates', 'at', 'athleta', 'attorney', 'au', 'auction', 'audi',
  'audible', 'audio', 'auspost', 'author', 'auto', 'autos', 'aw', 'aws', 'ax', 'axa',
  'az', 'azure', 'ba', 'baby', 'baidu', 'banamex', 'band', 'bank', 'bar', 'barcelona',
  'barclaycard', 'barclays', 'barefoot', 'bargains', 'baseball', 'basketball', 'bauhaus', 'bayern', 'bb', 'bbc',
  'bbt', 'bbva', 'bcg', 'bcn', 'bd', 'be', 'beats', 'beauty', 'beer', 'berlin',
  'best', 'bestbuy', 'bet', 'bf', 'bg', 'bh', 'bharti', 'bi', 'bible', 'bid',
  'bike', 'bing', 'bingo', 'bio', 'biz', 'bj', 'black', 'blackfriday', 'blockbuster', 'blog',
  'bloomberg', 'blue', 'bm', 'bms', 'bmw', 'bn', 'bnpparibas', 'bo', 'boats', 'boehringer',
  'bofa', 'bom', 'bond', 'boo', 'book', 'booking', 'bosch', 'bostik', 'boston', 'bot',
  'boutique', 'box', 'br', 'bradesco', 'bridgestone', 'broadway', 'broker', 'brother', 'brussels', 'bs',
  'bt', 'build', 'builders', 'business', 'buy', 'buzz', 'bv', 'bw', 'by', 'bz',
  'bzh', 'ca', 'cab', 'cafe', 'cal', 'call', 'calvinklein', 'cam', 'camera', 'camp',
  'canon', 'capetown', 'capital', 'capitalone', 'car', 'caravan', 'cards', 'care', 'career', 'careers',
  'cars', 'casa', 'case', 'cash', 'casino', 'cat', 'catering', 'catholic', 'cba', 'cbn',
  'cbre', 'cc', 'cd', 'center', 'ceo', 'cern', 'cf', 'cfa', 'cfd', 'cg',
  'ch', 'chanel', 'channel', 'charity', 'chase', 'chat', 'cheap', 'chintai', 'christmas', 'chrome',
  'church', 'ci', 'cipriani', 'circle', 'cisco', 'citadel', 'citi', 'citic', 'city', 'ck',
  'cl', 'claims', 'cleaning', 'click', 'clinic', 'clinique', 'clothing', 'cloud', 'club', 'clubmed',
  'cm', 'cn', 'co', 'coach', 'codes', 'coffee', 'college', 'cologne', 'com', 'commbank',
  'community', 'company', 'compare', 'computer', 'comsec', 'condos', 'construction', 'consulting', 'contact', 'contractors',
  'cooking', 'cool', 'coop', 'corsica', 'country', 'coupon', 'coupons', 'courses', 'cpa', 'cr',
  'credit', 'creditcard', 'creditunion', 'cricket', 'crown', 'crs', 'cruise', 'cruises', 'cu', 'cuisinella',
  'cv', 'cw', 'cx', 'cy', 'cymru', 'cyou', 'cz', 'dad', 'dance', 'data',
  'date', 'dating', 'datsun', 'day', 'dclk', 'dds', 'de', 'deal', 'dealer', 'deals',
  'degree', 'delivery', 'dell', 'deloitte', 'delta', 'democrat', 'dental', 'dentist', 'desi', 'design',
  'dev', 'dhl', 'diamonds', 'diet', 'digital', 'direct', 'directory', 'discount', 'discover', 'dish',
  'diy', 'dj', 'dk', 'dm', 'dnp', 'do', 'docs', 'doctor', 'dog', 'domains',
  'dot', 'download', 'drive', 'dtv', 'dubai', 'dupont', 'durban', 'dvag', 'dvr', 'dz',
  'earth', 'eat', 'ec', 'eco', 'edeka', 'edu', 'education', 'ee', 'eg', 'email',
  'emerck', 'energy', 'engineer', 'engineering', 'enterprises', 'epson', 'equipment', 'er', 'ericsson', 'erni',
  'es', 'esq', 'estate', 'et', 'eu', 'eurovision', 'eus', 'events', 'exchange', 'expert',
  'exposed', 'express', 'extraspace', 'fage', 'fail', 'fairwinds', 'faith', 'family', 'fan', 'fans',
  'farm', 'farmers', 'fashion', 'fast', 'fedex', 'feedback', 'ferrari', 'ferrero', 'fi', 'fidelity',
  'fido', 'film', 'final', 'finance', 'financial', 'fire', 'firestone', 'firmdale', 'fish', 'fishing',
  'fit', 'fitness', 'fj', 'fk', 'flickr', 'flights', 'flir', 'florist', 'flowers', 'fly',
  'fm', 'fo', 'foo', 'food', 'football', 'ford', 'forex', 'forsale', 'forum', 'foundation',
  'fox', 'fr', 'free', 'fresenius', 'frl', 'frogans', 'frontier', 'ftr', 'fujitsu', 'fun',
  'fund', 'furniture', 'futbol', 'fyi', 'ga', 'gal', 'gallery', 'gallo', 'gallup', 'game',
  'games', 'gap', 'garden', 'gay', 'gb', 'gbiz', 'gd', 'gdn', 'ge', 'gea',
  'gent', 'genting', 'george', 'gf', 'gg', 'ggee', 'gh', 'gi', 'gift', 'gifts',
  'gives', 'giving', 'gl', 'glass', 'gle', 'global', 'globo', 'gm', 'gmail', 'gmbh',
  'gmo', 'gmx', 'gn', 'godaddy', 'gold', 'goldpoint', 'golf', 'goo', 'goodyear', 'goog',
  'google', 'gop', 'got', 'gov', 'gp', 'gq', 'gr', 'grainger', 'graphics', 'gratis',
  'green', 'gripe', 'grocery', 'group', 'gs', 'gt', 'gu', 'gucci', 'guge', 'guide',
  'guitars', 'guru', 'gw', 'gy', 'hair', 'hamburg', 'hangout', 'haus', 'hbo', 'hdfc',
  'hdfcbank', 'health', 'healthcare', 'help', 'helsinki', 'here', 'hermes', 'hiphop', 'hisamitsu', 'hitachi',
  'hiv', 'hk', 'hkt', 'hm', 'hn', 'hockey', 'holdings', 'holiday', 'homedepot', 'homegoods',
  'homes', 'homesense', 'honda', 'horse', 'hospital', 'host', 'hosting', 'hot', 'hotels', 'hotmail',
  'house', 'how', 'hr', 'hsbc', 'ht', 'hu', 'hughes', 'hyatt', 'hyundai', 'ibm',
  'icbc', 'ice', 'icu', 'id', 'ie', 'ieee', 'ifm', 'ikano', 'il', 'im',
  'imamat', 'imdb', 'immo', 'immobilien', 'in', 'inc', 'industries', 'infiniti', 'info', 'ing',
  'ink', 'institute', 'insurance', 'insure', 'int', 'international', 'intuit', 'investments', 'io', 'ipiranga',
  'iq', 'ir', 'irish', 'is', 'ismaili', 'ist', 'istanbul', 'it', 'itau', 'itv',
  'jaguar', 'java', 'jcb', 'je', 'jeep', 'jetzt', 'jewelry', 'jio', 'jll', 'jm',
  'jmp', 'jnj', 'jo', 'jobs', 'joburg', 'jot', 'joy', 'jp', 'jpmorgan', 'jprs',
  'juegos', 'juniper', 'kaufen', 'kddi', 'ke', 'kerryhotels', 'kerryproperties', 'kfh', 'kg', 'kh',
  'ki', 'kia', 'kids', 'kim', 'kindle', 'kitchen', 'kiwi', 'km', 'kn', 'koeln',
  'komatsu', 'kosher', 'kp', 'kpmg', 'kpn', 'kr', 'krd', 'kred', 'kuokgroup', 'kw',
  'ky', 'kyoto', 'kz', 'la', 'lacaixa', 'lamborghini', 'lamer', 'land', 'landrover', 'lanxess',
  'lasalle', 'lat', 'latino', 'latrobe', 'law', 'lawyer', 'lb', 'lc', 'lds', 'lease',
  'leclerc', 'lefrak', 'legal', 'lego', 'lexus', 'lgbt', 'li', 'lidl', 'life', 'lifeinsurance',
  'lifestyle', 'lighting', 'like', 'lilly', 'limited', 'limo', 'lincoln', 'link', 'live', 'living',
  'lk', 'llc', 'llp', 'loan', 'loans', 'locker', 'locus', 'lol', 'london', 'lotte',
  'lotto', 'love', 'lpl', 'lplfinancial', 'lr', 'ls', 'lt', 'ltd', 'ltda', 'lu',
  'lundbeck', 'luxe', 'luxury', 'lv', 'ly', 'ma', 'madrid', 'maif', 'maison', 'makeup',
  'man', 'management', 'mango', 'map', 'market', 'marketing', 'markets', 'marriott', 'marshalls', 'mattel',
  'mba', 'mc', 'mckinsey', 'md', 'me', 'med', 'media', 'meet', 'melbourne', 'meme',
  'memorial', 'men', 'menu', 'merckmsd', 'mg', 'mh', 'miami', 'microsoft', 'mil', 'mini',
  'mint', 'mit', 'mitsubishi', 'mk', 'ml', 'mlb', 'mls', 'mm', 'mma', 'mn',
  'mo', 'mobi', 'mobile', 'moda', 'moe', 'moi', 'mom', 'monash', 'money', 'monster',
  'mormon', 'mortgage', 'moscow', 'moto', 'motorcycles', 'mov', 'movie', 'mp', 'mq', 'mr',
  'ms', 'msd', 'mt', 'mtn', 'mtr', 'mu', 'museum', 'music', 'mv', 'mw',
  'mx', 'my', 'mz', 'na', 'nab', 'nagoya', 'name', 'navy', 'nba', 'nc',
  'ne', 'nec', 'net', 'netbank', 'netflix', 'network', 'neustar', 'new', 'news', 'next',
  'nextdirect', 'nexus', 'nf', 'nfl', 'ng', 'ngo', 'nhk', 'ni', 'nico', 'nike',
  'nikon', 'ninja', 'nissan', 'nissay', 'nl', 'no', 'nokia', 'norton', 'now', 'nowruz',
  'nowtv', 'np', 'nr', 'nra', 'nrw', 'ntt', 'nu', 'nyc', 'nz', 'obi',
  'observer', 'office', 'okinawa', 'olayan', 'olayangroup', 'ollo', 'om', 'omega', 'one', 'ong',
  'onl', 'online', 'ooo', 'open', 'oracle', 'orange', 'org', 'organic', 'origins', 'osaka',
  'otsuka', 'ott', 'ovh', 'pa', 'page', 'panasonic', 'paris', 'pars', 'partners', 'parts',
  'party', 'pay', 'pccw', 'pe', 'pet', 'pf', 'pfizer', 'pg', 'ph', 'pharmacy',
  'phd', 'philips', 'phone', 'photo', 'photography', 'photos', 'physio', 'pics', 'pictet', 'pictures',
  'pid', 'pin', 'ping', 'pink', 'pioneer', 'pizza', 'pk', 'pl', 'place', 'play',
  'playstation', 'plumbing', 'plus', 'pm', 'pn', 'pnc', 'pohl', 'poker', 'politie', 'porn',
  'post', 'pr', 'praxi', 'press', 'prime', 'pro', 'prod', 'productions', 'prof', 'progressive',
  'promo', 'properties', 'property', 'protection', 'pru', 'prudential', 'ps', 'pt', 'pub', 'pw',
  'pwc', 'py', 'qa', 'qpon', 'quebec', 'quest', 'racing', 'radio', 're', 'read',
  'realestate', 'realtor', 'realty', 'recipes', 'red', 'redumbrella', 'rehab', 'reise', 'reisen', 'reit',
  'reliance', 'ren', 'rent', 'rentals', 'repair', 'report', 'republican', 'rest', 'restaurant', 'review',
  'reviews', 'rexroth', 'rich', 'richardli', 'ricoh', 'ril', 'rio', 'rip', 'ro', 'rocks',
  'rodeo', 'rogers', 'room', 'rs', 'rsvp', 'ru', 'rugby', 'ruhr', 'run', 'rw',
  'rwe', 'ryukyu', 'sa', 'saarland', 'safe', 'safety', 'sakura', 'sale', 'salon', 'samsclub',
  'samsung', 'sandvik', 'sandvikcoromant', 'sanofi', 'sap', 'sarl', 'sas', 'save', 'saxo', 'sb',
  'sbi', 'sbs', 'sc', 'scb', 'schaeffler', 'schmidt', 'scholarships', 'school', 'schule', 'schwarz',
  'science', 'scot', 'sd', 'se', 'search', 'seat', 'secure', 'security', 'seek', 'select',
  'sener', 'services', 'seven', 'sew', 'sex', 'sexy', 'sfr', 'sg', 'sh', 'shangrila',
  'sharp', 'shell', 'shia', 'shiksha', 'shoes', 'shop', 'shopping', 'shouji', 'show', 'si',
  'silk', 'sina', 'singles', 'site', 'sj', 'sk', 'ski', 'skin', 'sky', 'skype',
  'sl', 'sling', 'sm', 'smart', 'smile', 'sn', 'sncf', 'so', 'soccer', 'social',
  'softbank', 'software', 'sohu', 'solar', 'solutions', 'song', 'sony', 'soy', 'spa', 'space',
  'sport', 'spot', 'sr', 'srl', 'ss', 'st', 'stada', 'staples', 'star', 'statebank',
  'statefarm', 'stc', 'stcgroup', 'stockholm', 'storage', 'store', 'stream', 'studio', 'study', 'style',
  'su', 'sucks', 'supplies', 'supply', 'support', 'surf', 'surgery', 'suzuki', 'sv', 'swatch',
  'swiss', 'sx', 'sy', 'sydney', 'systems', 'sz', 'tab', 'taipei', 'talk', 'taobao',
  'target', 'tatamotors', 'tatar', 'tattoo', 'tax', 'taxi', 'tc', 'tci', 'td', 'tdk',
  'team', 'tech', 'technology', 'tel', 'temasek', 'tennis', 'teva', 'tf', 'tg', 'th',
  'thd', 'theater', 'theatre', 'tiaa', 'tickets', 'tienda', 'tips', 'tires', 'tirol', 'tj',
  'tjmaxx', 'tjx', 'tk', 'tkmaxx', 'tl', 'tm', 'tmall', 'tn', 'to', 'today',
  'tokyo', 'tools', 'top', 'toray', 'toshiba', 'total', 'tours', 'town', 'toyota', 'toys',
  'tr', 'trade', 'trading', 'training', 'travel', 'travelers', 'travelersinsurance', 'trust', 'trv', 'tt',
  'tube', 'tui', 'tunes', 'tushu', 'tv', 'tvs', 'tw', 'tz', 'ua', 'ubank',
  'ubs', 'ug', 'uk', 'unicom', 'university', 'uno', 'uol', 'ups', 'us', 'uy',
  'uz', 'va', 'vacations', 'vana', 'vanguard', 'vc', 've', 'vegas', 'ventures', 'verisign',
  'versicherung', 'vet', 'vg', 'vi', 'viajes', 'video', 'vig', 'viking', 'villas', 'vin',
  'vip', 'virgin', 'visa', 'vision', 'viva', 'vivo', 'vlaanderen', 'vn', 'vodka', 'volvo',
  'vote', 'voting', 'voto', 'voyage', 'vu', 'wales', 'walmart', 'walter', 'wang', 'wanggou',
  'watch', 'watches', 'weather', 'weatherchannel', 'webcam', 'weber', 'website', 'wed', 'wedding', 'weibo',
  'weir', 'wf', 'whoswho', 'wien', 'wiki', 'williamhill', 'win', 'windows', 'wine', 'winners',
  'wme', 'wolterskluwer', 'woodside', 'work', 'works', 'world', 'wow', 'ws', 'wtc', 'wtf',
  'xbox', 'xerox', 'xihuan', 'xin', 'xxx', 'xyz', 'yachts', 'yahoo', 'yamaxun', 'yandex',
  'ye', 'yodobashi', 'yoga', 'yokohama', 'you', 'youtube', 'yt', 'yun', 'za', 'zappos',
  'zara', 'zero', 'zip', 'zm', 'zone', 'zuerich', 'zw',
  };
}

/// What [LinkFinder] found in a piece of text.
enum LinkKind { web, email, phone }

class LinkMatch {
  const LinkMatch(this.start, this.end, this.kind, this.target);

  /// Position in the text (UTF-16 offsets).
  final int start;
  final int end;
  final LinkKind kind;

  /// The address to open: a cleaned web link, mailto: or tel:.
  final String target;
}

/// CR-09.4.1 / CR-09.4.3 – finds web links (full, www. and plain domains),
/// email addresses and Bangladeshi mobile numbers when text is displayed.
class LinkFinder {
  LinkFinder._();

  static final _email = RegExp(r'[A-Za-z0-9._%+\-]+@([A-Za-z0-9\-]+\.)+[A-Za-z]{2,}');
  static final _phone = RegExp(r'(?<![\d+])(?:\+?880|0)1[3-9]\d{8}(?!\d)');
  static final _web = RegExp(
    r'(?:https?://[^\s<>"]+)|(?:www\.[^\s<>"]+)|(?<![@\w.\-/])(?:[A-Za-z0-9](?:[A-Za-z0-9\-]*[A-Za-z0-9])?\.)+[A-Za-z]{2,}(?::\d{1,5})?(?:[/?#][^\s<>"]*)?',
    caseSensitive: false,
  );

  static List<LinkMatch> find(String text) {
    final out = <LinkMatch>[];
    bool free(int s, int e) => out.every((m) => e <= m.start || s >= m.end);

    for (final m in _email.allMatches(text)) {
      final host = m[0]!.substring(m[0]!.indexOf('@') + 1).toLowerCase();
      if (!LinkRules.hostIsPublic(host)) continue;
      out.add(LinkMatch(m.start, m.end, LinkKind.email, 'mailto:${m[0]}'));
    }
    for (final m in _phone.allMatches(text)) {
      if (!free(m.start, m.end)) continue;
      out.add(LinkMatch(m.start, m.end, LinkKind.phone, 'tel:${m[0]}'));
    }
    for (final m in _web.allMatches(text)) {
      var s = m[0]!;
      // Punctuation at the end belongs to the sentence, not to the link.
      while (s.isNotEmpty && '.,;:!?\'"'.contains(s[s.length - 1])) {
        s = s.substring(0, s.length - 1);
      }
      for (final pair in const [(')', '('), (']', '['), ('}', '{')]) {
        while (s.endsWith(pair.$1) && pair.$1.allMatches(s).length > pair.$2.allMatches(s).length) {
          s = s.substring(0, s.length - 1);
        }
      }
      final end = m.start + s.length;
      if (s.isEmpty || !free(m.start, end)) continue;
      final url = LinkRules.clean(s);
      if (url == null) continue;
      out.add(LinkMatch(m.start, end, LinkKind.web, url));
    }
    out.sort((a, b) => a.start.compareTo(b.start));
    return out;
  }
}
