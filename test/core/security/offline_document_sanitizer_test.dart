import 'package:flutter_test/flutter_test.dart';
import 'package:tamalock/core/media/offline_document_sanitizer.dart';

void main() {
  group('Offline HTML/SVG Sanitizer', () {
    test('handles adversarial unclosed tags/URLs in linear time and preserves safe markup', () {
      final sw = Stopwatch()..start();
      final unclosedScripts = List.filled(25000, '<script>').join();
      final unclosedForeign = List.filled(25000, '<foreignObject>').join();
      final unclosedUrls = List.filled(15000, 'url(https://evil.test/').join();
      final unclosedImports = List.filled(
        15000,
        '@import "https://evil.test/',
      ).join();

      final htmlOut = sanitizeOfflineHtml(
        '$unclosedScripts$unclosedUrls$unclosedImports',
      );
      final svgOut = sanitizeOfflineSvg('$unclosedForeign$unclosedUrls');
      sw.stop();

      expect(sw.elapsedMilliseconds, lessThan(500));
      expect(htmlOut.toLowerCase().contains('<script'), isFalse);
      expect(htmlOut.toLowerCase().contains('https://evil.test'), isFalse);
      expect(svgOut.toLowerCase().contains('<foreignobject'), isFalse);
      expect(svgOut.toLowerCase().contains('https://evil.test'), isFalse);

      final validSvg =
          '<svg viewBox="0 0 100 100"><defs><linearGradient id="g"></linearGradient></defs>'
          '<script>alert(1)</script><foreignObject><div>x</div></foreignObject>'
          '<image href="https://tracker.test/p.png" xlink:href="https://tracker.test/q.png"/>'
          '<rect fill="url(https://evil.test/bg)" stroke="url(#g)"/></svg>';
      final cleanSvg = sanitizeOfflineSvg(validSvg);
      expect(cleanSvg, contains('viewBox="0 0 100 100"'));
      expect(cleanSvg, contains('<linearGradient id="g">'));
      expect(cleanSvg, contains('stroke="url(#g)"'));
      expect(cleanSvg, isNot(contains('<script')));
      expect(cleanSvg, isNot(contains('foreignObject')));
      expect(cleanSvg, isNot(contains('tracker.test')));
      expect(cleanSvg, isNot(contains('evil.test')));

      final validHtml =
          '<p>Safe</p><script>bad()</script><iframe src="https://x.test"></iframe>'
          '<meta http-equiv="refresh" content="0"><link rel="stylesheet" href="https://x.test">'
          '<div style="background:url(https://x.test/a.png)">ok</div>'
          '<style>@import url("https://x.test/c.css");</style>';
      final cleanHtml = sanitizeOfflineHtml(validHtml);
      expect(cleanHtml, contains('<p>Safe</p>'));
      expect(cleanHtml, contains('ok'));
      expect(cleanHtml, isNot(contains('bad()')));
      expect(cleanHtml, isNot(contains('<iframe')));
      expect(cleanHtml, isNot(contains('<meta')));
      expect(cleanHtml, isNot(contains('<link')));
      expect(cleanHtml, isNot(contains('x.test')));
    });

    test('blocks nested-tag splicing, @import splicing, and href attribute splicing', () {
      const htmlCases = [
        '<scr<script></script>ipt>alert(1)</scr<script></script>ipt>',
        '<<script></script>script>alert(1)</<script></script>script>',
        '</<script></script>script>',
        '<if<script></script>rame src="https://evil.test">x</if<script></script>rame>',
        '<li<script></script>nk rel="stylesheet" href="https://evil.test/a.css">',
        '<nos<script></script>cript>hidden</nos<script></script>cript>',
        '<href="https://evil.test"script>alert(1)</script>',
      ];
      for (final raw in htmlCases) {
        final out = sanitizeOfflineHtml(raw).toLowerCase();
        expect(out, isNot(contains('<script')), reason: 'raw: $raw -> $out');
        expect(out, isNot(contains('</script')), reason: 'raw: $raw -> $out');
        expect(out, isNot(contains('<iframe')), reason: 'raw: $raw -> $out');
        expect(out, isNot(contains('<link')), reason: 'raw: $raw -> $out');
        expect(out, isNot(contains('<noscript')), reason: 'raw: $raw -> $out');
      }

      final svgSplice = sanitizeOfflineSvg(
        '<svg><for<script></script>eignObject><div>x</div></for<script></script>eignObject></svg>',
      ).toLowerCase();
      expect(svgSplice, isNot(contains('<foreignobject')));
      expect(svgSplice, isNot(contains('</foreignobject')));

      final importSplice = sanitizeOfflineHtml(
        '<style>@im@import;port "https://evil.test/a.css";</style>',
      ).toLowerCase();
      expect(importSplice, isNot(contains('@import')));
      expect(importSplice, contains('@im/* */port'));
    });

    test('enforces offline allowlist against entity, CSS-escape, path, and SVG data URI bypasses', () {
      final svgOut = sanitizeOfflineSvg(
        '<svg>'
        '<image href="&#x68;ttps://evil.test/p.png"/>'
        '<image href="&#x66;ile:///etc/passwd"/>'
        '<image href="/etc/passwd"/>'
        '<image href="data:image/svg+xml;base64,PHN2Zz4="/>'
        '<rect style="fill:url(&#x68;ttps://evil.test/p.png)"/>'
        '<rect style="fill:url(\\68 ttps://evil.test/p.png)"/>'
        '<rect style="fill:url(/etc/passwd)"/>'
        '<rect style=\'fill:url("https://evil.test/a)b.png")\'/>'
        '</svg>',
      );
      expect(svgOut, isNot(contains('evil.test')));
      expect(svgOut, isNot(contains('/etc/passwd')));
      expect(svgOut, isNot(contains('data:image/svg+xml')));
      expect(svgOut, isNot(contains('&#x68;')));
      expect(svgOut, isNot(contains('&#x66;')));
      expect(svgOut, isNot(contains('\\68')));
      expect(svgOut, contains('fill:none'));

      final htmlOut = sanitizeOfflineHtml(
        '<div style="background:url(&#x68;ttps://evil.test/p.png)">a</div>'
        '<style>div{background:url(\\68 ttps://evil.test/p.png)}</style>'
        '<style>div{background:url(/etc/passwd)}</style>'
        '<style>div{background:url("https://evil.test/a)b.png")}</style>',
      );
      expect(htmlOut, isNot(contains('evil.test')));
      expect(htmlOut, isNot(contains('/etc/passwd')));
      expect(htmlOut, isNot(contains('&#x68;')));
      expect(htmlOut, isNot(contains('\\68')));
      expect(htmlOut, contains('background:none'));
    });

    test('preserves safe local refs, inline raster data URIs, comments, PIs, and runs in linear time', () {
      const safeSvg =
          '<?xml version="1.0"?>'
          '<!-- ok -->'
          '<svg viewBox="0 0 10 10">'
          '<use href="#grad1" xlink:href="#clip1"/>'
          '<rect fill="url(#grad1)"/>'
          '<image href="data:image/png;base64,iVBORw0KGgo="/>'
          '<rect style="fill:url(&quot;x&quot;)"/>'
          '<rect style=\'fill:url("data:image/webp;base64,UklGRg==")\'/>'
          '<text>a &lt; b</text>'
          '</svg>';
      final cleanSvg = sanitizeOfflineSvg(safeSvg);
      expect(cleanSvg, contains('<?xml version="1.0"?>'));
      expect(cleanSvg, contains('<!-- ok -->'));
      expect(cleanSvg, contains('href="#grad1"'));
      expect(cleanSvg, contains('xlink:href="#clip1"'));
      expect(cleanSvg, contains('fill="url(#grad1)"'));
      expect(cleanSvg, contains('href="data:image/png;base64,iVBORw0KGgo="'));
      expect(cleanSvg, contains('url("data:image/webp;base64,UklGRg==")'));
      expect(cleanSvg, contains('a &lt; b'));
      expect(cleanSvg, contains('fill:none'));

      final malformedSvg = sanitizeOfflineSvg(
        '<svg><text>a < b</text><image href="https://evil.test/p.png"/></svg>',
      );
      expect(malformedSvg, isEmpty);

      final sw = Stopwatch()..start();
      final unclosedScripts = List.filled(25000, '<script>').join();
      final unclosedUrls = List.filled(25000, 'url("https://evil.test/').join();
      final unclosedImports = List.filled(
        25000,
        '@import "https://evil.test/',
      ).join();
      final htmlPerf = sanitizeOfflineHtml(
        '$unclosedScripts$unclosedUrls$unclosedImports',
      );
      sw.stop();

      expect(sw.elapsedMilliseconds, lessThan(500));
      expect(htmlPerf.toLowerCase(), isNot(contains('<script')));
      expect(htmlPerf.toLowerCase(), isNot(contains('@import')));
      expect(htmlPerf.toLowerCase(), isNot(contains('https://evil.test')));
    });

    test(
      'handles repeated comma-less data:image/png;a references in linear time',
      () {
        final cssPayload = List.filled(3000, 'url(data:image/png;a)').join();
        final hrefPayload = List.filled(
          3000,
          '<image href="data:image/png;a"/>',
        ).join();
        final sw = Stopwatch()..start();
        final htmlNoComma = sanitizeOfflineHtml(cssPayload);
        final htmlLateComma = sanitizeOfflineHtml('$cssPayload,');
        final svgNoComma = sanitizeOfflineSvg('$cssPayload$hrefPayload');
        final svgLateComma = sanitizeOfflineSvg('$cssPayload$hrefPayload,');
        sw.stop();

        expect(sw.elapsedMilliseconds, lessThan(500));
        expect(htmlNoComma, isNot(contains('data:image/png;a')));
        expect(htmlLateComma, isNot(contains('data:image/png;a')));
        expect(svgNoComma, isNot(contains('data:image/png;a')));
        expect(svgLateComma, isNot(contains('data:image/png;a')));
      },
    );

    test('strips XML namespace-aliased *:href attributes while preserving local fragments', () {
      const raw =
          '<svg xmlns:x="http://www.w3.org/1999/xlink">'
          '<image x:href="https://evil.test/p.png"/>'
          '<image custom.ns:href="file:///etc/passwd"/>'
          '<image href:href="https://evil.test/p.png"/>'
          '<image xhref:href="https://evil.test/p.png"/>'
          '<image custom.href:href="file:///etc/passwd"/>'
          '<image data-href:href="https://evil.test/p.png"/>'
          '<use x:href="#local-id"/>'
          '<use href:href="#local-id"/>'
          '<use href="#ok" href:href="https://evil.test/p.png"/>'
          '</svg>';
      final out = sanitizeOfflineSvg(raw);
      expect(out, isNot(contains('evil.test')));
      expect(out, isNot(contains('x:href="https')));
      expect(out, isNot(contains('/etc/passwd')));
      expect(out, isNot(contains('custom.ns:href')));
      expect(out, isNot(contains('href:href="https')));
      expect(out, isNot(contains('xhref:href')));
      expect(out, isNot(contains('custom.href:href')));
      expect(out, isNot(contains('data-href:href')));
      expect(out, contains('x:href="#local-id"'));
      expect(out, contains('href:href="#local-id"'));
      expect(out, contains('href="#ok"'));

      final malformedAttrSvg = sanitizeOfflineSvg(
        '<svg><use href="#ok"href:href="https://evil.test/p.png"/></svg>',
      );
      expect(malformedAttrSvg, isEmpty);
    });

    test('strips @import rules inside SVG style blocks and prevents @import splicing', () {
      const raw =
          '<svg><style>'
          '@import "https://evil.test/x.css"; '
          "@import 'https://evil.test/y.css'; "
          '@im@import;port "https://evil.test/z.css";'
          '</style></svg>';
      final out = sanitizeOfflineSvg(raw).toLowerCase();
      expect(out, isNot(contains('@import')));
      expect(out, isNot(contains('x.css')));
      expect(out, isNot(contains('y.css')));
      expect(out, contains('@im/* */port'));
    });

    test('blocks SVG href quote-desync bypasses', () {
      const payloads = [
        '<svg><image data-x="href=\'#" href="https://evil.example/track.png" data-y="\'"/></svg>',
        '<svg><image data-x="href=\'data:image/png," href="https://evil.example/track.png" data-y="\'"/></svg>',
        '<svg><!-- href=\'# --><image href="https://evil.example/track.png"/><!-- \' --></svg>',
        '<svg><image data-x=\'href="#\' href="https://evil.example/track.png" data-y=\'"\'/></svg>',
        '<svg><image data-x=\'href="\' data-y=\'"\' data-z="\'" href="https://evil.example/track.png"/></svg>',
        '<svg><image href=https://evil.example/track.png/></svg>',
        '<svg><desc>href=\'#</desc><image href="https://evil.example/track.png"/><desc>\'</desc></svg>',
      ];
      for (final raw in payloads) {
        final out = sanitizeOfflineSvg(raw).toLowerCase();
        expect(out, isNot(contains('evil.example')), reason: 'Failed on: $raw');
      }
    });

    test('blocks CSS url() quote-desync bypasses', () {
      const payloads = [
        '<div style=\'content:"url(#"; background-image: url(https://evil.example/track.png); content:")"\'>x</div>',
        '<p>url(#" </p><div style="background:url(https://evil.example/track.png)"></div><p>")</p>',
        '<div style=\'content:"url(data:image/png,"; background-image: url(https://evil.example/track.png); content:")"\'>x</div>',
      ];
      for (final raw in payloads) {
        final out = sanitizeOfflineHtml(raw).toLowerCase();
        expect(out, isNot(contains('evil.example')), reason: 'Failed on: $raw');
      }
    });

    test('strictly allowlists fragment and raster data URI syntax', () {
      const safe =
          '<svg>'
          '<use href="#grad-1.foo_2"/>'
          '<image href="data:image/png;base64,iVBORw0KGgo="/>'
          '<image href="data:image/png,%89PNG"/>'
          '</svg>';
      final cleanOut = sanitizeOfflineSvg(safe);
      expect(cleanOut, contains('href="#grad-1.foo_2"'));
      expect(cleanOut, contains('href="data:image/png;base64,iVBORw0KGgo="'));
      expect(cleanOut, contains('href="data:image/png,%89PNG"'));

      const rejected =
          '<svg>'
          '<use href="#a b"/>'
          '<image href="data:image/png;base64,AA=BB"/>'
          '<image href="data:image/png;base64,AA&quot;x"/>'
          '<image href="data:image/png;base64,==="/>'
          '<rect style="fill:url(#a b)"/>'
          '</svg>';
      final rejectedOut = sanitizeOfflineSvg(rejected);
      expect(rejectedOut, isNot(contains('#a b')));
      expect(rejectedOut, isNot(contains('AA=BB')));
      expect(rejectedOut, isNot(contains('AA&quot;x')));
      expect(rejectedOut, isNot(contains('===')));
      expect(rejectedOut, contains('fill:none'));
    });

    test('strips DTD internal subsets and blocks entity desync bypasses', () {
      const payloads = [
        '<!DOCTYPE svg [ <!ENTITY x "<!--"> ]><svg><image href="https://evil.example/track.png"/></svg>',
        '<!DOCTYPE svg [ <!ENTITY x "<!--"> ]><svg><image href="https://evil.example/track.png"/><!-- end --></svg>',
        '<!DOCTYPE svg [ <!-- ]> " --> <!ENTITY x "<![CDATA["> ]><svg><image href="https://evil.example/track.png"/><![CDATA[ end ]]></svg>',
        '<!DOCTYPE svg [ <!ENTITY x "<?"> ]><svg><image href="https://evil.example/track.png"/><?end?></svg>',
      ];
      for (final raw in payloads) {
        final out = sanitizeOfflineSvg(raw).toLowerCase();
        expect(out, isNot(contains('evil.example')), reason: 'Failed on: $raw');
        expect(out, isNot(contains('<!doctype')), reason: 'Failed on: $raw');
        expect(out, isNot(contains('<!entity')), reason: 'Failed on: $raw');
      }
    });

    test('fails closed on unclosed comments, CDATA, PIs, bogus comments, and xml-stylesheet', () {
      const payloads = [
        '<!-- unclosed <svg><image href="https://evil.example/track.png"/></svg>',
        '<![CDATA[ unclosed <svg><image href="https://evil.example/track.png"/></svg>',
        '<?x><svg><image href="https://evil.example/track.png"/></svg>',
        '<!--><svg><image href="https://evil.example/track.png"/><!-- end --></svg>',
        '<!---><svg><image href="https://evil.example/track.png"/><!-- end --></svg>',
        '<!-- a --!><svg><image href="https://evil.example/track.png"/><!-- end --></svg>',
        '<svg><image data-x=\'unclosed><image href="https://evil.example/track.png"/></svg>',
      ];
      for (final raw in payloads) {
        final out = sanitizeOfflineSvg(raw).toLowerCase();
        expect(out, isNot(contains('evil.example')), reason: 'Failed on: $raw');
      }

      const withStylesheet =
          '<?xml version="1.0"?>'
          '<!-- ok -->'
          '<?xml-stylesheet type="text/css" href="https://evil.example/a.css"?>'
          '<svg><use href="#ok"/></svg>';
      final cleaned = sanitizeOfflineSvg(withStylesheet);
      expect(cleaned, contains('<?xml version="1.0"?>'));
      expect(cleaned, contains('<!-- ok -->'));
      expect(cleaned, contains('href="#ok"'));
      expect(cleaned.toLowerCase(), isNot(contains('xml-stylesheet')));
      expect(cleaned.toLowerCase(), isNot(contains('evil.example')));
    });

    test('preserves double-quoted inline raster data URIs and does not truncate on unclosed url("', () {
      const htmlDataUri =
          '<div style=\'background:url("data:image/png;base64,iVBORw0KGgo=")\'>ok</div>';
      final cleanHtmlData = sanitizeOfflineHtml(htmlDataUri);
      expect(cleanHtmlData, contains('data:image/png;base64,iVBORw0KGgo='));

      const htmlUnclosed =
          '<p>example url("unclosed</p><p>kept</p>'
          '<div style="background:url(https://evil.test/x.png)">safe</div>'
          '<style>@import "https://evil.test/y.css";</style>';
      final cleanHtmlUnclosed = sanitizeOfflineHtml(htmlUnclosed);
      expect(cleanHtmlUnclosed, contains('<p>kept</p>'));
      expect(cleanHtmlUnclosed, isNot(contains('evil.test')));
      expect(cleanHtmlUnclosed, isNot(contains('@import')));

      const svgUnclosed =
          '<svg><!-- url("unclosed --><text>kept</text>'
          '<rect style="fill:url(https://evil.test/z.png)"/></svg>';
      final cleanSvgUnclosed = sanitizeOfflineSvg(svgUnclosed);
      expect(cleanSvgUnclosed, contains('<text>kept</text>'));
      expect(cleanSvgUnclosed, isNot(contains('evil.test')));
    });

    test(
      'strips unsafe img[src] by default and preserves only when opted in',
      () {
        const htmlWithImg =
            '<p>hi</p><img src="https://evil.test/tracker.png" alt="x">';
        final stripped = sanitizeOfflineHtml(htmlWithImg);
        expect(stripped, isNot(contains('evil.test')));
        expect(stripped, isNot(contains('src=')));

        final preserved = sanitizeOfflineHtml(
          htmlWithImg,
          preserveImgSrcForWidgetInterception: true,
        );
        expect(preserved, contains('src="https://evil.test/tracker.png"'));
      },
    );
  });
}
