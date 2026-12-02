-- ════════════════════════════════════════════════════════════════════════
-- DIU Pulse 1.1 · Migration 15 · Event rules: dates, registration, card date,
-- links, rich-text description and video details
-- (Master Update Specification v3.0: CR-01, CR-09.3, CR-09.5, CR-10;
--  B15.1 rows 3, 4 and 6 in one file, because all three rewrite the same
--  validation function)
--
-- 1. Settings with fixed ranges: max_lead_days 60 (14–60), draft_idle_days 60,
--    max_photos 5 (1–5), max_photo_mb 15 (5–20), storage_quota_mb 1024,
--    email_daily_budget 200 (0–250), support_reply_text (≤ 60) — ranges of CR-05.5.
-- 2. is_safe_link(): http/https, no spaces, a real top-level domain, no
--    private or local addresses (CR-09.3.6–09.3.9).
-- 3. Events: registration opens / closes, card date, description document
--    (rich text, ≤ 40 KB) with its plain-text copy, video details.
-- 4. events_before_write: the 60-day window from the setting, registration
--    rules, card-date rules, safe links, description rules.
-- 5. Postpone refuses a start before the registration deadline (CR-01.2.9).
-- 6. Change alerts also for new registration dates; never for description,
--    photo, video or card-label changes (CR-17.1.2–17.1.3).
-- ════════════════════════════════════════════════════════════════════════

-- ── 1. Settings ─────────────────────────────────────────────────────────
insert into public.app_config (key, value) values
  ('max_lead_days',      '60'),
  ('draft_idle_days',    '60'),
  ('max_photos',         '5'),
  ('max_photo_mb',       '15'),
  ('storage_quota_mb',   '1024'),
  ('email_daily_budget', '200'),
  ('support_reply_text', '"We reply within 48 hours."')
on conflict (key) do update set value = excluded.value, updated_at = now();

-- The ranges of CR-01.1.3, CR-08.1.2 and CR-17.2.4 hold for every way a
-- value is changed (App settings in Phase 3, or SQL by hand).
create or replace function public.app_config_ranges()
returns trigger language plpgsql set search_path = public as $$
declare
  v numeric;
begin
  if new.key in ('max_lead_days', 'max_photos', 'max_photo_mb', 'storage_quota_mb', 'email_daily_budget') then
    if jsonb_typeof(new.value) <> 'number' then
      raise exception '% must be a number.', new.key using errcode = 'P0001';
    end if;
    v := (new.value #>> '{}')::numeric;
    if (new.key = 'max_lead_days'      and v not between 14 and 60)
    or (new.key = 'max_photos'         and v not between 1 and 5)
    or (new.key = 'max_photo_mb'       and v not between 5 and 20)
    or (new.key = 'storage_quota_mb'   and v not between 100 and 102400)
    or (new.key = 'email_daily_budget' and v not between 0 and 250) then
      raise exception 'The value % is outside the allowed range for %.', v, new.key using errcode = 'P0001';
    end if;
  elsif new.key = 'support_reply_text' then
    if jsonb_typeof(new.value) <> 'string' or char_length(btrim(new.value #>> '{}')) not between 3 and 60 then
      raise exception 'support_reply_text must be 3–60 characters.' using errcode = 'P0001';
    end if;
  end if;
  return new;
end $$;

drop trigger if exists app_config_ranges on public.app_config;
create trigger app_config_ranges before insert or update on public.app_config
  for each row execute function public.app_config_ranges();

create or replace function public.config_int(p_key text, p_default int)
returns int language sql stable security definer set search_path = public as $$
  select coalesce((select (value #>> '{}')::int from app_config where key = p_key), p_default)
$$;

-- ── 2. Safe links (CR-09.3) ─────────────────────────────────────────────
-- Real top-level domains (IANA list, ASCII forms). "e.g.", "10.30 AM",
-- "Mr.Rahman" and "photo.jpg" are not links because their endings are not
-- in this list (CR-09.3.7).
create table if not exists public.link_tlds (tld text primary key);
alter table public.link_tlds enable row level security;
insert into public.link_tlds (tld) values
  ('aaa'),('aarp'),('abb'),('abbott'),('abbvie'),('abc'),('able'),('abogado'),('abudhabi'),('ac'),('academy'),('accenture'),
  ('accountant'),('accountants'),('aco'),('actor'),('ad'),('ads'),('adult'),('ae'),('aeg'),('aero'),('aetna'),('af'),
  ('afl'),('africa'),('ag'),('agakhan'),('agency'),('ai'),('aig'),('airbus'),('airforce'),('airtel'),('akdn'),('al'),
  ('alibaba'),('alipay'),('allfinanz'),('allstate'),('ally'),('alsace'),('alstom'),('am'),('amazon'),('americanexpress'),('americanfamily'),('amex'),
  ('amfam'),('amica'),('amsterdam'),('analytics'),('android'),('anquan'),('anz'),('ao'),('aol'),('apartments'),('app'),('apple'),
  ('aq'),('aquarelle'),('ar'),('arab'),('aramco'),('archi'),('army'),('arpa'),('art'),('arte'),('as'),('asda'),
  ('asia'),('associates'),('at'),('athleta'),('attorney'),('au'),('auction'),('audi'),('audible'),('audio'),('auspost'),('author'),
  ('auto'),('autos'),('aw'),('aws'),('ax'),('axa'),('az'),('azure'),('ba'),('baby'),('baidu'),('banamex'),
  ('band'),('bank'),('bar'),('barcelona'),('barclaycard'),('barclays'),('barefoot'),('bargains'),('baseball'),('basketball'),('bauhaus'),('bayern'),
  ('bb'),('bbc'),('bbt'),('bbva'),('bcg'),('bcn'),('bd'),('be'),('beats'),('beauty'),('beer'),('berlin'),
  ('best'),('bestbuy'),('bet'),('bf'),('bg'),('bh'),('bharti'),('bi'),('bible'),('bid'),('bike'),('bing'),
  ('bingo'),('bio'),('biz'),('bj'),('black'),('blackfriday'),('blockbuster'),('blog'),('bloomberg'),('blue'),('bm'),('bms'),
  ('bmw'),('bn'),('bnpparibas'),('bo'),('boats'),('boehringer'),('bofa'),('bom'),('bond'),('boo'),('book'),('booking'),
  ('bosch'),('bostik'),('boston'),('bot'),('boutique'),('box'),('br'),('bradesco'),('bridgestone'),('broadway'),('broker'),('brother'),
  ('brussels'),('bs'),('bt'),('build'),('builders'),('business'),('buy'),('buzz'),('bv'),('bw'),('by'),('bz'),
  ('bzh'),('ca'),('cab'),('cafe'),('cal'),('call'),('calvinklein'),('cam'),('camera'),('camp'),('canon'),('capetown'),
  ('capital'),('capitalone'),('car'),('caravan'),('cards'),('care'),('career'),('careers'),('cars'),('casa'),('case'),('cash'),
  ('casino'),('cat'),('catering'),('catholic'),('cba'),('cbn'),('cbre'),('cc'),('cd'),('center'),('ceo'),('cern'),
  ('cf'),('cfa'),('cfd'),('cg'),('ch'),('chanel'),('channel'),('charity'),('chase'),('chat'),('cheap'),('chintai'),
  ('christmas'),('chrome'),('church'),('ci'),('cipriani'),('circle'),('cisco'),('citadel'),('citi'),('citic'),('city'),('ck'),
  ('cl'),('claims'),('cleaning'),('click'),('clinic'),('clinique'),('clothing'),('cloud'),('club'),('clubmed'),('cm'),('cn'),
  ('co'),('coach'),('codes'),('coffee'),('college'),('cologne'),('com'),('commbank'),('community'),('company'),('compare'),('computer'),
  ('comsec'),('condos'),('construction'),('consulting'),('contact'),('contractors'),('cooking'),('cool'),('coop'),('corsica'),('country'),('coupon'),
  ('coupons'),('courses'),('cpa'),('cr'),('credit'),('creditcard'),('creditunion'),('cricket'),('crown'),('crs'),('cruise'),('cruises'),
  ('cu'),('cuisinella'),('cv'),('cw'),('cx'),('cy'),('cymru'),('cyou'),('cz'),('dad'),('dance'),('data'),
  ('date'),('dating'),('datsun'),('day'),('dclk'),('dds'),('de'),('deal'),('dealer'),('deals'),('degree'),('delivery'),
  ('dell'),('deloitte'),('delta'),('democrat'),('dental'),('dentist'),('desi'),('design'),('dev'),('dhl'),('diamonds'),('diet'),
  ('digital'),('direct'),('directory'),('discount'),('discover'),('dish'),('diy'),('dj'),('dk'),('dm'),('dnp'),('do'),
  ('docs'),('doctor'),('dog'),('domains'),('dot'),('download'),('drive'),('dtv'),('dubai'),('dupont'),('durban'),('dvag'),
  ('dvr'),('dz'),('earth'),('eat'),('ec'),('eco'),('edeka'),('edu'),('education'),('ee'),('eg'),('email'),
  ('emerck'),('energy'),('engineer'),('engineering'),('enterprises'),('epson'),('equipment'),('er'),('ericsson'),('erni'),('es'),('esq'),
  ('estate'),('et'),('eu'),('eurovision'),('eus'),('events'),('exchange'),('expert'),('exposed'),('express'),('extraspace'),('fage'),
  ('fail'),('fairwinds'),('faith'),('family'),('fan'),('fans'),('farm'),('farmers'),('fashion'),('fast'),('fedex'),('feedback'),
  ('ferrari'),('ferrero'),('fi'),('fidelity'),('fido'),('film'),('final'),('finance'),('financial'),('fire'),('firestone'),('firmdale'),
  ('fish'),('fishing'),('fit'),('fitness'),('fj'),('fk'),('flickr'),('flights'),('flir'),('florist'),('flowers'),('fly'),
  ('fm'),('fo'),('foo'),('food'),('football'),('ford'),('forex'),('forsale'),('forum'),('foundation'),('fox'),('fr'),
  ('free'),('fresenius'),('frl'),('frogans'),('frontier'),('ftr'),('fujitsu'),('fun'),('fund'),('furniture'),('futbol'),('fyi'),
  ('ga'),('gal'),('gallery'),('gallo'),('gallup'),('game'),('games'),('gap'),('garden'),('gay'),('gb'),('gbiz'),
  ('gd'),('gdn'),('ge'),('gea'),('gent'),('genting'),('george'),('gf'),('gg'),('ggee'),('gh'),('gi'),
  ('gift'),('gifts'),('gives'),('giving'),('gl'),('glass'),('gle'),('global'),('globo'),('gm'),('gmail'),('gmbh'),
  ('gmo'),('gmx'),('gn'),('godaddy'),('gold'),('goldpoint'),('golf'),('goo'),('goodyear'),('goog'),('google'),('gop'),
  ('got'),('gov'),('gp'),('gq'),('gr'),('grainger'),('graphics'),('gratis'),('green'),('gripe'),('grocery'),('group'),
  ('gs'),('gt'),('gu'),('gucci'),('guge'),('guide'),('guitars'),('guru'),('gw'),('gy'),('hair'),('hamburg'),
  ('hangout'),('haus'),('hbo'),('hdfc'),('hdfcbank'),('health'),('healthcare'),('help'),('helsinki'),('here'),('hermes'),('hiphop'),
  ('hisamitsu'),('hitachi'),('hiv'),('hk'),('hkt'),('hm'),('hn'),('hockey'),('holdings'),('holiday'),('homedepot'),('homegoods'),
  ('homes'),('homesense'),('honda'),('horse'),('hospital'),('host'),('hosting'),('hot'),('hotels'),('hotmail'),('house'),('how'),
  ('hr'),('hsbc'),('ht'),('hu'),('hughes'),('hyatt'),('hyundai'),('ibm'),('icbc'),('ice'),('icu'),('id'),
  ('ie'),('ieee'),('ifm'),('ikano'),('il'),('im'),('imamat'),('imdb'),('immo'),('immobilien'),('in'),('inc'),
  ('industries'),('infiniti'),('info'),('ing'),('ink'),('institute'),('insurance'),('insure'),('int'),('international'),('intuit'),('investments'),
  ('io'),('ipiranga'),('iq'),('ir'),('irish'),('is'),('ismaili'),('ist'),('istanbul'),('it'),('itau'),('itv'),
  ('jaguar'),('java'),('jcb'),('je'),('jeep'),('jetzt'),('jewelry'),('jio'),('jll'),('jm'),('jmp'),('jnj'),
  ('jo'),('jobs'),('joburg'),('jot'),('joy'),('jp'),('jpmorgan'),('jprs'),('juegos'),('juniper'),('kaufen'),('kddi'),
  ('ke'),('kerryhotels'),('kerryproperties'),('kfh'),('kg'),('kh'),('ki'),('kia'),('kids'),('kim'),('kindle'),('kitchen'),
  ('kiwi'),('km'),('kn'),('koeln'),('komatsu'),('kosher'),('kp'),('kpmg'),('kpn'),('kr'),('krd'),('kred'),
  ('kuokgroup'),('kw'),('ky'),('kyoto'),('kz'),('la'),('lacaixa'),('lamborghini'),('lamer'),('land'),('landrover'),('lanxess'),
  ('lasalle'),('lat'),('latino'),('latrobe'),('law'),('lawyer'),('lb'),('lc'),('lds'),('lease'),('leclerc'),('lefrak'),
  ('legal'),('lego'),('lexus'),('lgbt'),('li'),('lidl'),('life'),('lifeinsurance'),('lifestyle'),('lighting'),('like'),('lilly'),
  ('limited'),('limo'),('lincoln'),('link'),('live'),('living'),('lk'),('llc'),('llp'),('loan'),('loans'),('locker'),
  ('locus'),('lol'),('london'),('lotte'),('lotto'),('love'),('lpl'),('lplfinancial'),('lr'),('ls'),('lt'),('ltd'),
  ('ltda'),('lu'),('lundbeck'),('luxe'),('luxury'),('lv'),('ly'),('ma'),('madrid'),('maif'),('maison'),('makeup'),
  ('man'),('management'),('mango'),('map'),('market'),('marketing'),('markets'),('marriott'),('marshalls'),('mattel'),('mba'),('mc'),
  ('mckinsey'),('md'),('me'),('med'),('media'),('meet'),('melbourne'),('meme'),('memorial'),('men'),('menu'),('merckmsd'),
  ('mg'),('mh'),('miami'),('microsoft'),('mil'),('mini'),('mint'),('mit'),('mitsubishi'),('mk'),('ml'),('mlb'),
  ('mls'),('mm'),('mma'),('mn'),('mo'),('mobi'),('mobile'),('moda'),('moe'),('moi'),('mom'),('monash'),
  ('money'),('monster'),('mormon'),('mortgage'),('moscow'),('moto'),('motorcycles'),('mov'),('movie'),('mp'),('mq'),('mr'),
  ('ms'),('msd'),('mt'),('mtn'),('mtr'),('mu'),('museum'),('music'),('mv'),('mw'),('mx'),('my'),
  ('mz'),('na'),('nab'),('nagoya'),('name'),('navy'),('nba'),('nc'),('ne'),('nec'),('net'),('netbank'),
  ('netflix'),('network'),('neustar'),('new'),('news'),('next'),('nextdirect'),('nexus'),('nf'),('nfl'),('ng'),('ngo'),
  ('nhk'),('ni'),('nico'),('nike'),('nikon'),('ninja'),('nissan'),('nissay'),('nl'),('no'),('nokia'),('norton'),
  ('now'),('nowruz'),('nowtv'),('np'),('nr'),('nra'),('nrw'),('ntt'),('nu'),('nyc'),('nz'),('obi'),
  ('observer'),('office'),('okinawa'),('olayan'),('olayangroup'),('ollo'),('om'),('omega'),('one'),('ong'),('onl'),('online'),
  ('ooo'),('open'),('oracle'),('orange'),('org'),('organic'),('origins'),('osaka'),('otsuka'),('ott'),('ovh'),('pa'),
  ('page'),('panasonic'),('paris'),('pars'),('partners'),('parts'),('party'),('pay'),('pccw'),('pe'),('pet'),('pf'),
  ('pfizer'),('pg'),('ph'),('pharmacy'),('phd'),('philips'),('phone'),('photo'),('photography'),('photos'),('physio'),('pics'),
  ('pictet'),('pictures'),('pid'),('pin'),('ping'),('pink'),('pioneer'),('pizza'),('pk'),('pl'),('place'),('play'),
  ('playstation'),('plumbing'),('plus'),('pm'),('pn'),('pnc'),('pohl'),('poker'),('politie'),('porn'),('post'),('pr'),
  ('praxi'),('press'),('prime'),('pro'),('prod'),('productions'),('prof'),('progressive'),('promo'),('properties'),('property'),('protection'),
  ('pru'),('prudential'),('ps'),('pt'),('pub'),('pw'),('pwc'),('py'),('qa'),('qpon'),('quebec'),('quest'),
  ('racing'),('radio'),('re'),('read'),('realestate'),('realtor'),('realty'),('recipes'),('red'),('redumbrella'),('rehab'),('reise'),
  ('reisen'),('reit'),('reliance'),('ren'),('rent'),('rentals'),('repair'),('report'),('republican'),('rest'),('restaurant'),('review'),
  ('reviews'),('rexroth'),('rich'),('richardli'),('ricoh'),('ril'),('rio'),('rip'),('ro'),('rocks'),('rodeo'),('rogers'),
  ('room'),('rs'),('rsvp'),('ru'),('rugby'),('ruhr'),('run'),('rw'),('rwe'),('ryukyu'),('sa'),('saarland'),
  ('safe'),('safety'),('sakura'),('sale'),('salon'),('samsclub'),('samsung'),('sandvik'),('sandvikcoromant'),('sanofi'),('sap'),('sarl'),
  ('sas'),('save'),('saxo'),('sb'),('sbi'),('sbs'),('sc'),('scb'),('schaeffler'),('schmidt'),('scholarships'),('school'),
  ('schule'),('schwarz'),('science'),('scot'),('sd'),('se'),('search'),('seat'),('secure'),('security'),('seek'),('select'),
  ('sener'),('services'),('seven'),('sew'),('sex'),('sexy'),('sfr'),('sg'),('sh'),('shangrila'),('sharp'),('shell'),
  ('shia'),('shiksha'),('shoes'),('shop'),('shopping'),('shouji'),('show'),('si'),('silk'),('sina'),('singles'),('site'),
  ('sj'),('sk'),('ski'),('skin'),('sky'),('skype'),('sl'),('sling'),('sm'),('smart'),('smile'),('sn'),
  ('sncf'),('so'),('soccer'),('social'),('softbank'),('software'),('sohu'),('solar'),('solutions'),('song'),('sony'),('soy'),
  ('spa'),('space'),('sport'),('spot'),('sr'),('srl'),('ss'),('st'),('stada'),('staples'),('star'),('statebank'),
  ('statefarm'),('stc'),('stcgroup'),('stockholm'),('storage'),('store'),('stream'),('studio'),('study'),('style'),('su'),('sucks'),
  ('supplies'),('supply'),('support'),('surf'),('surgery'),('suzuki'),('sv'),('swatch'),('swiss'),('sx'),('sy'),('sydney'),
  ('systems'),('sz'),('tab'),('taipei'),('talk'),('taobao'),('target'),('tatamotors'),('tatar'),('tattoo'),('tax'),('taxi'),
  ('tc'),('tci'),('td'),('tdk'),('team'),('tech'),('technology'),('tel'),('temasek'),('tennis'),('teva'),('tf'),
  ('tg'),('th'),('thd'),('theater'),('theatre'),('tiaa'),('tickets'),('tienda'),('tips'),('tires'),('tirol'),('tj'),
  ('tjmaxx'),('tjx'),('tk'),('tkmaxx'),('tl'),('tm'),('tmall'),('tn'),('to'),('today'),('tokyo'),('tools'),
  ('top'),('toray'),('toshiba'),('total'),('tours'),('town'),('toyota'),('toys'),('tr'),('trade'),('trading'),('training'),
  ('travel'),('travelers'),('travelersinsurance'),('trust'),('trv'),('tt'),('tube'),('tui'),('tunes'),('tushu'),('tv'),('tvs'),
  ('tw'),('tz'),('ua'),('ubank'),('ubs'),('ug'),('uk'),('unicom'),('university'),('uno'),('uol'),('ups'),
  ('us'),('uy'),('uz'),('va'),('vacations'),('vana'),('vanguard'),('vc'),('ve'),('vegas'),('ventures'),('verisign'),
  ('versicherung'),('vet'),('vg'),('vi'),('viajes'),('video'),('vig'),('viking'),('villas'),('vin'),('vip'),('virgin'),
  ('visa'),('vision'),('viva'),('vivo'),('vlaanderen'),('vn'),('vodka'),('volvo'),('vote'),('voting'),('voto'),('voyage'),
  ('vu'),('wales'),('walmart'),('walter'),('wang'),('wanggou'),('watch'),('watches'),('weather'),('weatherchannel'),('webcam'),('weber'),
  ('website'),('wed'),('wedding'),('weibo'),('weir'),('wf'),('whoswho'),('wien'),('wiki'),('williamhill'),('win'),('windows'),
  ('wine'),('winners'),('wme'),('wolterskluwer'),('woodside'),('work'),('works'),('world'),('wow'),('ws'),('wtc'),('wtf'),
  ('xbox'),('xerox'),('xihuan'),('xin'),('xxx'),('xyz'),('yachts'),('yahoo'),('yamaxun'),('yandex'),('ye'),('yodobashi'),
  ('yoga'),('yokohama'),('you'),('youtube'),('yt'),('yun'),('za'),('zappos'),('zara'),('zero'),('zip'),('zm'),
  ('zone'),('zuerich'),('zw')
on conflict do nothing;
revoke all on public.link_tlds from anon, authenticated;

create or replace function public.is_private_host(p_host text)
returns boolean language sql immutable set search_path = '' as $$
  select p_host is null
      or p_host = ''
      or p_host = 'localhost' or p_host like '%.localhost' or p_host like '%.local' or p_host like '%.internal'
      or p_host ~ '^(0|10|127)\.'
      or p_host ~ '^169\.254\.'
      or p_host ~ '^192\.168\.'
      or p_host ~ '^172\.(1[6-9]|2[0-9]|3[01])\.'
      or p_host ~ '^100\.(6[4-9]|[7-9][0-9]|1[01][0-9]|12[0-7])\.'
      or p_host ~ '^\[' -- IPv6 literals are never needed for event links
$$;

-- A link is safe when it is http(s), has no spaces or control characters,
-- its host is not private, and the host ends in a real top-level domain
-- (or is a public IPv4 address).
create or replace function public.is_safe_link(p_url text)
returns boolean language plpgsql stable security definer set search_path = public as $$
declare
  v_host text;
  v_tld  text;
begin
  if p_url is null or char_length(p_url) > 2000 or p_url ~ '[\s[:cntrl:]]' then
    return false;
  end if;
  if p_url !~* '^https?://' then
    return false;
  end if;
  v_host := lower(substring(p_url from '^[A-Za-z]+://(?:[^/@?#]*@)?([^/:?#]+)'));
  if v_host is null or public.is_private_host(v_host) then
    return false;
  end if;
  if v_host ~ '^[0-9]{1,3}(\.[0-9]{1,3}){3}$' then
    return true;
  end if;
  if v_host !~ '^([a-z0-9]([a-z0-9-]*[a-z0-9])?\.)+[a-z0-9-]{2,}$' then
    return false;
  end if;
  v_tld := substring(v_host from '\.([a-z0-9-]+)$');
  return exists (select 1 from link_tlds where tld = v_tld);
end $$;

-- ── 3. Event columns ────────────────────────────────────────────────────
alter table public.events
  add column if not exists registration_opens_at  timestamptz,
  add column if not exists registration_closes_at timestamptz,
  add column if not exists card_date_mode   text not null default 'event',
  add column if not exists card_date_text   text,
  add column if not exists description_doc  jsonb,
  add column if not exists description_text text not null default '',
  add column if not exists video_platform   text,
  add column if not exists video_kind       text,
  add column if not exists video_title      text,
  add column if not exists video_duration_s integer,
  add column if not exists video_cover_path text,
  add column if not exists video_cover_source text not null default 'auto',
  add column if not exists video_playable   boolean not null default false,
  add column if not exists registration_open_notified boolean not null default false;

alter table public.events drop constraint if exists events_registration_url_check;
alter table public.events drop constraint if exists events_registration_url_rule;
alter table public.events add constraint events_registration_url_rule check (
  registration_url is null or (char_length(registration_url) <= 500 and registration_url ~* '^https?://[^\s]+$'));
alter table public.events drop constraint if exists events_card_date_mode_check;
alter table public.events add constraint events_card_date_mode_check
  check (card_date_mode in ('event', 'registration_deadline', 'custom'));
alter table public.events drop constraint if exists events_card_date_text_check;
alter table public.events add constraint events_card_date_text_check
  check (card_date_text is null or char_length(card_date_text) between 3 and 40);
alter table public.events drop constraint if exists events_description_doc_size;
alter table public.events add constraint events_description_doc_size
  check (description_doc is null or octet_length(description_doc::text) <= 40960);
alter table public.events drop constraint if exists events_description_text_len;
alter table public.events add constraint events_description_text_len check (char_length(description_text) <= 3000);
alter table public.events drop constraint if exists events_video_cover_source_check;
alter table public.events add constraint events_video_cover_source_check
  check (video_cover_source in ('auto', 'photo', 'picked'));
alter table public.events drop constraint if exists events_video_details_check;
alter table public.events add constraint events_video_details_check check (
      (video_platform is null or char_length(video_platform) <= 30)
  and (video_kind is null or video_kind in ('video', 'reel', 'short', 'live', 'post', 'file', 'page'))
  and (video_title is null or char_length(video_title) <= 200)
  and (video_duration_s is null or video_duration_s between 0 and 86400)
  and (video_cover_path is null or char_length(video_cover_path) <= 300));

-- Existing descriptions keep working: their plain-text copy is the old text.
update public.events set description_text = left(description_md, 3000)
 where description_doc is null and description_text = '' and description_md <> '';

-- ── 4. Rich-text description (CR-09.5.10, CR-09.5.12, CR-09.5.14) ───────
-- The document is a Quill Delta: a list of {"insert": text, "attributes": {...}}.
-- Only the toolbar's formatting is accepted; colours only from the fixed
-- palettes (the light-theme value is stored; the app shows its dark twin
-- in dark themes); links must be safe.
create or replace function public.description_doc_problem(p_doc jsonb)
returns text language plpgsql stable security definer set search_path = public as $$
declare
  v_op   jsonb;
  v_key  text;
  v_val  jsonb;
  v_text text := '';
begin
  if p_doc is null then
    return null;
  end if;
  if jsonb_typeof(p_doc) <> 'array' or jsonb_array_length(p_doc) = 0 or jsonb_array_length(p_doc) > 5000 then
    return 'shape';
  end if;
  for v_op in select * from jsonb_array_elements(p_doc) loop
    if jsonb_typeof(v_op) <> 'object' or jsonb_typeof(v_op -> 'insert') is distinct from 'string' then
      return 'insert';
    end if;
    for v_key in select jsonb_object_keys(v_op) loop
      if v_key not in ('insert', 'attributes') then
        return 'key ' || v_key;
      end if;
    end loop;
    if v_op ? 'attributes' then
      if jsonb_typeof(v_op -> 'attributes') <> 'object' then
        return 'attributes';
      end if;
      for v_key, v_val in select * from jsonb_each(v_op -> 'attributes') loop
        if v_key in ('bold', 'italic', 'underline') then
          if v_val <> 'true'::jsonb then return v_key; end if;
        elsif v_key = 'color' then
          if v_val #>> '{}' not in ('#C62828', '#B45309', '#2E7D32', '#1565C0', '#6A1B9A', '#455A64') then
            return 'color';
          end if;
        elsif v_key = 'background' then
          if v_val #>> '{}' not in ('#FFF176', '#C8E6C9', '#BBDEFB', '#F8BBD0') then
            return 'background';
          end if;
        elsif v_key = 'header' then
          if v_val not in ('1'::jsonb, '2'::jsonb, '3'::jsonb) then return 'header'; end if;
        elsif v_key = 'align' then
          if v_val #>> '{}' not in ('center', 'right', 'justify') then return 'align'; end if;
        elsif v_key = 'list' then
          if v_val #>> '{}' not in ('bullet', 'ordered') then return 'list'; end if;
        elsif v_key = 'link' then
          if jsonb_typeof(v_val) <> 'string' or not public.is_safe_link(v_val #>> '{}') then return 'link'; end if;
        else
          return 'attribute ' || v_key;
        end if;
      end loop;
    end if;
    v_text := v_text || (v_op ->> 'insert');
  end loop;
  if right(v_text, 1) <> E'\n' then
    return 'end';
  end if;
  return null;
end $$;

-- What students see: the text without formatting (a link counts as its
-- shown text, CR-09.5.8).
create or replace function public.description_doc_text(p_doc jsonb)
returns text language sql immutable set search_path = '' as $$
  select btrim(coalesce(string_agg(op ->> 'insert', '' order by ord), ''), E' \n\t')
    from jsonb_array_elements(coalesce(p_doc, '[]'::jsonb)) with ordinality as x(op, ord)
$$;

-- ── 5. Validation of every event row ────────────────────────────────────
create or replace function public.events_before_write()
returns trigger language plpgsql set search_path = public as $$
declare
  v_now timestamptz := now();
  v_dates_changed boolean;
  v_nested boolean := pg_trigger_depth() > 1;   -- updates made by other triggers
  v_max_days int := public.config_int('max_lead_days', 60);
  v_problem text;
begin
  new.title := btrim(new.title);
  new.venue := btrim(coalesce(new.venue, ''));
  new.description_md := btrim(coalesce(new.description_md, ''));
  new.video_url := nullif(btrim(coalesce(new.video_url, '')), '');
  new.registration_url := nullif(btrim(coalesce(new.registration_url, '')), '');
  new.status_note := nullif(btrim(coalesce(new.status_note, '')), '');
  new.card_date_text := nullif(btrim(coalesce(new.card_date_text, '')), '');
  new.video_title := nullif(btrim(coalesce(new.video_title, '')), '');

  if tg_op = 'INSERT' then
    new.created_by := coalesce(new.created_by, auth.uid());
    new.updated_by := new.created_by;
    new.registration_open_notified := false;
    v_dates_changed := true;
  else
    v_dates_changed := new.starts_at is distinct from old.starts_at
                    or new.ends_at   is distinct from old.ends_at;
    if not v_nested then
      new.updated_at := v_now;
      new.updated_by := coalesce(auth.uid(), new.updated_by);
    end if;
    if new.organizer_id is distinct from old.organizer_id then
      raise exception 'An event cannot be moved to another organizer.' using errcode = 'P0001';
    end if;
    -- A new opening time can be announced again.
    if new.registration_opens_at is distinct from old.registration_opens_at then
      new.registration_open_notified := false;
    end if;
  end if;

  -- Dates (CR-01.1).
  if new.ends_at is not null and new.ends_at < new.starts_at then
    raise exception 'The end must be after the start.' using errcode = 'P0001';
  end if;
  if new.ends_at is not null and new.ends_at > new.starts_at + interval '7 days' then
    raise exception 'An event can last at most 7 days.' using errcode = 'P0001';
  end if;
  -- CR-01.1.2: checked when an event is published, when the date of a
  -- published or postponed event changes, and when it is postponed. Drafts
  -- are not checked (CR-09.6.2); their date picker offers the same range.
  if new.status in ('published', 'postponed')
     and (tg_op = 'INSERT' or old.status in ('draft', 'cancelled') or v_dates_changed) then
    if new.starts_at < v_now + interval '55 minutes' then
      raise exception 'The event must start at least 1 hour from now.' using errcode = 'P0001';
    end if;
    if new.starts_at > v_now + make_interval(days => v_max_days) + interval '5 minutes' then
      raise exception 'The event can start at most % days from now (by %).', v_max_days,
        to_char((v_now + make_interval(days => v_max_days)) at time zone 'Asia/Dhaka', 'FMDD Mon')
        using errcode = 'P0001';
    end if;
  end if;

  -- Registration period (CR-01.2.2).
  if new.registration_opens_at is not null and new.registration_closes_at is null then
    raise exception 'Choose when registration closes.' using errcode = 'P0001';
  end if;
  if new.registration_opens_at is not null and new.registration_opens_at >= new.registration_closes_at then
    raise exception 'Registration must open before it closes.' using errcode = 'P0001';
  end if;
  if new.registration_closes_at is not null and new.registration_closes_at > new.starts_at then
    raise exception 'Registration must close before the event starts.' using errcode = 'P0001';
  end if;

  -- Date shown on the card (CR-01.5).
  if new.card_date_mode = 'registration_deadline' and new.registration_closes_at is null then
    raise exception 'The card can show the registration deadline only when registration closes is set.'
      using errcode = 'P0001';
  end if;
  if new.card_date_mode = 'custom' then
    if new.card_date_text is null or char_length(new.card_date_text) not between 3 and 40
       or new.card_date_text ~ '[\r\n]' then
      raise exception 'Write 3–40 characters for the card date, on one line.' using errcode = 'P0001';
    end if;
  else
    new.card_date_text := null;
  end if;

  -- Links (CR-09.3.9, CR-10.6.1).
  if new.registration_url is not null and not public.is_safe_link(new.registration_url) then
    raise exception 'The registration link doesn''t look like a web link. Example: forms.gle/abc or https://example.com'
      using errcode = 'P0001';
  end if;
  if new.video_url is not null and not public.is_safe_link(new.video_url) then
    raise exception 'The video link doesn''t look like a web link. Example: youtu.be/abc or https://example.com'
      using errcode = 'P0001';
  end if;
  if new.video_url is null then
    new.video_platform := null; new.video_kind := null; new.video_title := null;
    new.video_duration_s := null; new.video_playable := false;
    if new.video_cover_source = 'auto' then new.video_cover_path := null; end if;
  end if;

  -- Description (CR-09.5.8, CR-09.5.10, CR-09.5.14).
  if new.description_doc is not null then
    v_problem := public.description_doc_problem(new.description_doc);
    if v_problem is not null then
      raise exception 'The description contains formatting that isn''t allowed.' using errcode = 'P0001';
    end if;
    new.description_text := public.description_doc_text(new.description_doc);
    new.description_md := '';           -- the old Markdown is replaced by the document
  else
    new.description_text := new.description_md;
  end if;
  if char_length(new.description_text) > 3000 then
    raise exception 'The description can have at most 3,000 characters.' using errcode = 'P0001';
  end if;

  if new.status <> 'draft' then
    if char_length(new.title) < 5 then
      raise exception 'The title needs at least 5 characters.' using errcode = 'P0001';
    end if;
    if char_length(new.venue) < 3 then
      raise exception 'The venue needs at least 3 characters.' using errcode = 'P0001';
    end if;
    if char_length(new.description_text) < 20 then
      raise exception 'The description needs at least 20 characters.' using errcode = 'P0001';
    end if;
  end if;

  if new.status = 'published' and new.published_at is null then
    new.published_at := v_now;
  end if;

  new.delete_after := coalesce(new.ends_at, new.starts_at) + interval '24 hours';
  return new;
end $$;

-- ── 6. Postpone (CR-01.2.9) ─────────────────────────────────────────────
create or replace function public.postpone_event(p_event_id uuid, p_new_start timestamptz,
                                                 p_new_end timestamptz, p_note text)
returns void language plpgsql security definer set search_path = public as $$
declare
  v_status event_status;
  v_closes timestamptz;
begin
  perform require_active_profile();
  if not can_manage_event(p_event_id) then
    raise exception 'You can only change events of your own organizer.' using errcode = '42501';
  end if;
  select status, registration_closes_at into v_status, v_closes from events where id = p_event_id;
  if v_status not in ('published', 'postponed') then
    raise exception 'Only published events can be postponed.' using errcode = 'P0001';
  end if;
  if p_new_start is null then
    raise exception 'Choose the new start date and time.' using errcode = 'P0001';
  end if;
  if v_closes is not null and p_new_start < v_closes then
    raise exception 'Move the registration deadline first.' using errcode = 'P0001';
  end if;
  if char_length(btrim(coalesce(p_note, ''))) not between 3 and 300 then
    raise exception 'Give a short reason (3–300 characters).' using errcode = 'P0001';
  end if;
  update events
     set status = 'postponed', starts_at = p_new_start, ends_at = p_new_end, status_note = btrim(p_note)
   where id = p_event_id;   -- events_before_write checks the window and the 7-day limit
end $$;

-- ── 7. Change alerts (CR-17.1.2 / 17.1.3) ───────────────────────────────
create or replace function public.notify_event_change()
returns trigger language plpgsql security definer set search_path = public as $$
begin
  if pg_trigger_depth() > 1 or new.status = 'draft' then
    return null;
  end if;
  -- Description, photos, video and the card label are not news.
  if tg_op = 'UPDATE'
     and (new.status, new.title, new.venue, new.starts_at, new.ends_at, new.status_note,
          new.registration_opens_at, new.registration_closes_at)
         is not distinct from
         (old.status, old.title, old.venue, old.starts_at, old.ends_at, old.status_note,
          old.registration_opens_at, old.registration_closes_at) then
    return null;
  end if;
  perform call_edge('notify', jsonb_build_object(
    'kind', 'event_change',
    'op', tg_op,
    'actor_id', auth.uid(),
    'old', case when tg_op = 'UPDATE' then to_jsonb(old) - 'description_md' - 'description_doc' - 'description_text' end,
    'new', to_jsonb(new) - 'description_md' - 'description_doc' - 'description_text'));
  return null;
end $$;

-- ── 8. feed_events with the new columns ─────────────────────────────────
drop view if exists public.feed_events;
create view public.feed_events with (security_invoker = true) as
select e.id,
       e.organizer_id,
       o.name  as organizer_name,
       o.type  as organizer_type,
       e.category_id,
       c.name  as category_name,
       e.title,
       e.venue,
       e.description_md,
       e.description_doc,
       e.description_text,
       e.starts_at,
       e.ends_at,
       coalesce(e.ends_at, e.starts_at) as ends_effective,
       e.delete_after,
       e.status,
       e.status_note,
       e.registration_url,
       e.registration_opens_at,
       e.registration_closes_at,
       e.card_date_mode,
       e.card_date_text,
       e.video_url,
       e.video_platform,
       e.video_kind,
       e.video_title,
       e.video_duration_s,
       e.video_cover_path,
       e.video_cover_source,
       e.video_playable,
       e.published_at,
       e.created_at,
       e.updated_at,
       (select p.thumb_path from public.event_photos p
         where p.event_id = e.id order by p.sort_order, p.created_at limit 1) as thumb_path,
       (select count(*)::int from public.event_photos p where p.event_id = e.id) as photo_count,
       exists (select 1 from public.event_interests i
                where i.event_id = e.id and i.user_id = auth.uid()) as is_interested
  from public.events e
  join public.organizers o on o.id = e.organizer_id
  join public.categories c on c.id = e.category_id;

revoke all on public.feed_events from anon, authenticated;
grant select on public.feed_events to authenticated;

-- ── 9. Rights ───────────────────────────────────────────────────────────
revoke insert, update on public.events from authenticated;
grant insert (organizer_id, category_id, title, description_md, description_doc, venue, starts_at, ends_at,
              video_url, video_platform, video_kind, video_title, video_duration_s, video_cover_path,
              video_cover_source, video_playable, registration_url, registration_opens_at,
              registration_closes_at, card_date_mode, card_date_text)
  on public.events to authenticated;
grant update (category_id, title, description_md, description_doc, venue, starts_at, ends_at,
              video_url, video_platform, video_kind, video_title, video_duration_s, video_cover_path,
              video_cover_source, video_playable, registration_url, registration_opens_at,
              registration_closes_at, card_date_mode, card_date_text)
  on public.events to authenticated;

-- The checks run inside events_before_write with the caller's rights, so
-- signed-in people may run them (they only answer questions about text).
revoke execute on function public.app_config_ranges() from public, anon, authenticated;
revoke execute on function public.config_int(text, int), public.is_safe_link(text),
  public.is_private_host(text), public.description_doc_text(jsonb), public.description_doc_problem(jsonb)
  from public, anon;
grant execute on function public.config_int(text, int), public.is_safe_link(text),
  public.is_private_host(text), public.description_doc_text(jsonb), public.description_doc_problem(jsonb)
  to authenticated, service_role;

-- The old video rule is no longer used.
drop function if exists public.is_allowed_video_url(text);
