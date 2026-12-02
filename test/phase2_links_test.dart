import 'package:diu_pulse/core/utils/links.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('CR-09.3 link rules', () {
    test('accepts every common form and adds https://', () {
      expect(LinkRules.clean('cutt.ly/pylXiUJz'), 'https://cutt.ly/pylXiUJz');
      expect(LinkRules.clean('aidevfest.top/events'), 'https://aidevfest.top/events');
      expect(LinkRules.clean('forms.gle/abc123'), 'https://forms.gle/abc123');
      expect(LinkRules.clean('diu.edu.bd'), 'https://diu.edu.bd');
      expect(LinkRules.clean('www.example.com/a?b=1#top'), 'https://www.example.com/a?b=1#top');
      expect(LinkRules.clean('HTTPS://Example.COM/Path'), 'https://example.com/Path');
      expect(LinkRules.clean('https://example.com/বাংলা?q=ক'), 'https://example.com/বাংলা?q=ক');
    });

    test('removes tracking parts (CR-09.3.3)', () {
      expect(LinkRules.clean('https://youtu.be/abcdEFGH123?si=XYZ'), 'https://youtu.be/abcdEFGH123');
      expect(LinkRules.clean('example.com/x?utm_source=fb&id=7&fbclid=1'), 'https://example.com/x?id=7');
      expect(LinkRules.clean('example.com/x?si=keep'), 'https://example.com/x?si=keep');
      expect(LinkRules.clean('instagram.com/reel/abc/?igsh=MW'), 'https://instagram.com/reel/abc/');
    });

    test('http is accepted with a note (CR-09.3.5)', () {
      final c = LinkRules.check('http://example.com');
      expect(c.ok, isTrue);
      expect(c.insecure, isTrue);
    });

    test('refuses spaces, fake endings, unsafe types and private networks (CR-09.3.6/7)', () {
      for (final bad in [
        'not a link',
        'e.g',
        '10.30',
        'Mr.Rahman',
        'photo.jpg',
        'javascript:alert(1)',
        'data:text/html,x',
        'file:///etc/passwd',
        'intent://x',
        'content://x',
        'localhost/x',
        'http://127.0.0.1/x',
        'http://10.0.0.5',
        'http://192.168.0.1/admin',
        'http://172.20.1.1',
        'ftp://example.com',
      ]) {
        final c = LinkRules.check(bad);
        expect(c.ok, isFalse, reason: bad);
        expect(c.error, LinkRules.notALink, reason: bad);
      }
      expect(LinkRules.check('').isEmpty, isTrue);
    });

    test('short label (CR-09.4.2)', () {
      expect(LinkRules.shortLabel('https://www.example.com/'), 'example.com');
      final long = LinkRules.shortLabel('https://example.com/${'a' * 60}');
      expect(long.endsWith('…'), isTrue);
      expect(long.runes.length, 41);
    });
  });

  group('CR-09.4 clickable text', () {
    test('finds links, emails and Bangladeshi mobile numbers', () {
      const text = 'Register at cutt.ly/pylXiUJz or www.diu.edu.bd. Mail info@diu.edu.bd, '
          'call 01712345678 or +8801812345678. Starts 10.30 AM, e.g. Mr.Rahman (see https://a.io/x).';
      final found = LinkFinder.find(text);
      expect(found.map((m) => m.target).toList(), [
        'https://cutt.ly/pylXiUJz',
        'https://www.diu.edu.bd',
        'mailto:info@diu.edu.bd',
        'tel:01712345678',
        'tel:+8801812345678',
        'https://a.io/x',
      ]);
      expect(text.substring(found[1].start, found[1].end), 'www.diu.edu.bd');
    });
  });
}
