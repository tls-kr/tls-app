xquery version "3.1";

(:~ This library module contains XQSuite tests for the TLS-漢學文典 app.
 :
 : @author Christian Wittern
 : @version 0.6.0
 : @see http://wittern.org
 :)

module namespace tests = "http://hxwd.org/apps/tls-app/tests";

import module namespace app = "http://hxwd.org/app" at "app.xql";
import module namespace tlslib="http://hxwd.org/lib" at "tlslib.xql";
import module namespace lu="http://hxwd.org/lib/utils" at "lib/utils.xqm";
import module namespace toc="http://hxwd.org/lib/toc" at "lib/toc.xqm";
import module namespace lxp="http://hxwd.org/lib/export" at "lib/export.xqm";

import module namespace docx="http://hxwd.org/lib/export-docx" at "lib/export-docx.xqm";
import module namespace compression="http://exist-db.org/xquery/compression";

declare namespace w="http://schemas.openxmlformats.org/wordprocessingml/2006/main";
declare namespace r="http://schemas.openxmlformats.org/officeDocument/2006/relationships";
declare namespace test="http://exist-db.org/xquery/xqsuite";
declare namespace tei= "http://www.tei-c.org/ns/1.0";

declare variable $tests:map := map {1: 1};

declare variable $tests:seg := element {QName("http://www.tei-c.org/ns/1.0", "seg")} {};

declare
    %test:assertEquals("KR_1 KR_2", "KR_1")
    function tests:export-nested-sections() as xs:string* {
        let $body :=
            <tei:body>
                <tei:div><tei:head>Parent</tei:head>
                    <tei:div><tei:head>Child</tei:head><tei:seg xml:id="KR_1">甲</tei:seg></tei:div>
                    <tei:seg xml:id="KR_2">乙</tei:seg>
                </tei:div>
            </tei:body>
        for $key in ("KR_1:1", "KR_1:2")
        let $scope := lxp:scope($body, map { "scope": "section", "section": $key })
        return string-join($scope?segments/@xml:id, " ")
};

declare
    %test:assertEquals("KR_1:first", "KR_2:", "KR_3:third")
    function tests:export-rows-follow-source-order() as xs:string* {
        let $source := (
            <tei:seg xml:id="KR_1">甲</tei:seg>,
            <tei:seg xml:id="KR_2">乙</tei:seg>,
            <tei:seg xml:id="KR_3">丙</tei:seg>
        )
        let $translation := <tei:TEI><tei:text><tei:body>
            <tei:seg corresp="#KR_3">third</tei:seg>
            <tei:seg corresp="#KR_1">first</tei:seg>
            <tei:seg corresp="#KR_1">duplicate</tei:seg>
        </tei:body></tei:text></tei:TEI>
        for $row in lxp:rows(map { "segments": $source }, $translation, map { "include-source": true() })
        return $row?id || ":" || $row?translation
};

declare
    %test:assertEquals("Parent", "Child", "seg-KR_2", "true", "#f3faf0")
    function tests:export-outline-skips-untranslated-rows() as xs:string* {
        let $source := <tei:TEI><tei:text><tei:body>
            <tei:div><tei:head>Parent</tei:head><tei:seg xml:id="KR_1">甲</tei:seg>
                <tei:div><tei:head>Child</tei:head><tei:seg xml:id="KR_2" type="comm">乙</tei:seg></tei:div>
            </tei:div>
        </tei:body></tei:text></tei:TEI>
        let $translation := <tei:TEI><tei:text><tei:body>
            <tei:seg corresp="#KR_2">Second</tei:seg>
        </tei:body></tei:text></tei:TEI>
        let $scope := lxp:scope($source/tei:text/tei:body, map { "scope": "all" })
        let $params := map { "textid": "KR", "include-source": false(), "include-segid": false() }
        let $rows := lxp:rows($scope, $translation, $params)
        let $document := lxp:pdf-document(map { "source": $source, "translation": $translation }, $scope, $rows, $params)
        let $parent := $document/*:bookmark-tree/*:bookmark
        let $child := $parent/*:bookmark
        return (
            string($parent/*:bookmark-title),
            string($child/*:bookmark-title),
            string($child/@internal-destination),
            string(exists($document//*:block[@id = $child/@internal-destination])),
            string($document//*:block[@id = $child/@internal-destination]/@background-color)
        )
};

declare
    %test:assertTrue
    function tests:export-styles-headings-and-running-header() as xs:boolean {
        let $source := <tei:TEI><tei:text><tei:body><tei:div>
            <tei:head><tei:seg xml:id="KR_1">第一篇</tei:seg></tei:head>
            <tei:seg xml:id="KR_2" type="comm">注</tei:seg>
        </tei:div></tei:body></tei:text></tei:TEI>
        let $translation := <tei:TEI>
            <tei:teiHeader><tei:fileDesc>
                <tei:titleStmt><tei:editor role="translator">A. Translator</tei:editor></tei:titleStmt>
                <tei:sourceDesc><tei:bibl>Edition of 1928</tei:bibl></tei:sourceDesc>
            </tei:fileDesc></tei:teiHeader>
            <tei:text><tei:body><tei:seg corresp="#KR_1">Chapter One</tei:seg></tei:body></tei:text>
        </tei:TEI>
        let $scope := lxp:scope($source/tei:text/tei:body, map { "scope": "all" })
        let $params := map { "textid": "KR", "include-source": true() }
        let $selection := map { "source": $source, "translation": $translation }
        let $document := lxp:pdf-document($selection, $scope, lxp:rows($scope, $translation, $params), $params)
        let $header := $document//*:static-content[@flow-name = "xsl-region-before"]
        let $heading := $document//*:table-cell[*:block/@id = "seg-KR_1"]
        let $commentary := $document//*:table-body[*:table-cell/*:block/@id = "seg-KR_2"]
        return
            contains(string($header), "原文") and contains(string($header), "A. Translator · 1928") and
            $heading/@padding-top = "9pt" and $heading//*:block[@font-size = "13pt"]/@font-weight = "bold" and
            count($commentary/*:table-cell[@background-color = "#f3faf0"]) = 2 and
            not(contains(string($commentary), "Commentary"))
};

declare
    %test:assertEquals("seg-1,seg-2", "seg-3,seg-4", "seg-5", "part-3-of-3", "Whole text · Part 3 of 3")
    function tests:export-parts-cover-text-in-order() as xs:string* {
        let $segments := for $n in 1 to 5 return <tei:seg xml:id="seg-{$n}"/>
        let $limit := xs:positiveInteger(2)
        let $parts := for $n in 1 to lxp:part-count(count($segments), $limit)
                      return lxp:whole-scope($segments, $n, $limit)
        return (
            for $part in $parts return string-join($part?segments/@xml:id, ","),
            $parts[last()]?file-part,
            $parts[last()]?label
        )
};

declare
    %test:assertError("lxp:invalid")
    function tests:export-rejects-out-of-range-part() as map(*) {
        lxp:whole-scope(<tei:seg xml:id="seg-1"/>, 2, xs:positiveInteger(1))
};

declare
    %test:assertEquals("Juan 1", "Juan 2–3", "seg_CHANT_002-0", "seg_CHANT_002-1", "Whole text · Part 2 of 2 · Juan 2–3")
    function tests:export-parts-follow-legacy-juan-boundaries() as xs:string* {
        let $body := <tei:body>
            <tei:p><tei:seg xml:id="preface"/></tei:p>
            <tei:div><tei:seg xml:id="seg_CHANT_001-1"/><tei:seg xml:id="seg_CHANT_002-0"/></tei:div>
            <tei:div><tei:seg xml:id="seg_CHANT_002-1"/><tei:seg xml:id="seg_CHANT_002-2"/></tei:div>
            <tei:div><tei:seg xml:id="seg_CHANT_003-1"/></tei:div>
        </tei:body>
        let $segments := $body//tei:seg
        let $limit := xs:positiveInteger(4)
        let $parts := lxp:parts($segments, $limit)
        let $first := lxp:whole-scope($segments, 1, $limit)
        let $second := lxp:whole-scope($segments, 2, $limit)
        return (
            $parts ! lxp:juan-label(.),
            string($first?segments[last()]/@xml:id),
            string($second?segments[1]/@xml:id),
            $second?label
        )
};

declare
    %test:assertEquals("Juan 3, 5", "Juan 6 (portion 1 of 2)", "Juan 6 (portion 2 of 2)", "2", "2", "1")
    function tests:export-parts-handle-number-gaps-and-oversized-juan() as xs:string* {
        let $body := <tei:body><tei:div>
            <tei:div type="juan" n="003"><tei:seg xml:id="s1"/></tei:div>
            <tei:div type="juan" n="005"><tei:seg xml:id="s2"/></tei:div>
            <tei:div type="juan" n="006"><tei:seg xml:id="s3"/><tei:seg xml:id="s4"/><tei:seg xml:id="s5"/></tei:div>
        </tei:div></tei:body>
        let $parts := lxp:parts($body//tei:seg, xs:positiveInteger(2))
        return ($parts ! lxp:juan-label(.), $parts?count ! string(.))
};

declare
    %test:assertEquals("𪷏", "𪷏[U+25BE4]", "[U+1F600]", "true")
    function tests:export-unicode-fallback-retains-bookmarks-and-marks-replacements() as xs:string* {
        let $document :=
            <fo:root xmlns:fo="http://www.w3.org/1999/XSL/Format">
                <fo:bookmark-tree><fo:bookmark><fo:bookmark-title>𪷏</fo:bookmark-title></fo:bookmark></fo:bookmark-tree>
                <fo:page-sequence><fo:flow>
                    <fo:block><fo:basic-link>Source</fo:basic-link></fo:block>
                    <fo:block id="han"><fo:inline font-family="TLS Han B">𪷏𥯤</fo:inline></fo:block>
                    <fo:block id="other">😀</fo:block>
                </fo:flow></fo:page-sequence>
            </fo:root>
        let $fallback := lxp:pdf-unicode-fallback($document, 1)
        return (
            string($fallback//*:bookmark-title),
            string($fallback//*:block[@id = "han"]),
            string($fallback//*:block[@id = "other"]),
            string(exists($fallback//*:block[contains(., "Some supplementary characters")]))
        )
};

declare
    %test:assertEquals("true", "false", "false", "true")
    function tests:export-only-retries-fop-cmap-bounds-errors() as xs:string* {
        let $exception := "java.lang.ArrayIndexOutOfBoundsException"
        let $frame := "at org.apache.fop.pdf.PDFToUnicodeCMap$ToUnicodeCMapBuilder.writeBFCharEntries(PDFToUnicodeCMap.java:128)"
        return (
            lxp:pdf-cmap-error(($exception, $frame)),
            lxp:pdf-cmap-error($exception),
            lxp:pdf-cmap-error($frame),
            lxp:pdf-cmap-error("Caused by: " || $exception)
        ) ! string(.)
};

declare
    %test:assertEquals("https://hxwd.org/textview.html?location=KR_1&amp;prec=2&amp;foll=28", "first-including-carryover", "true")
    function tests:export-page-header-links-to-the-first-rendered-row() as xs:string* {
        let $rows := map { "id": "KR_1", "source": "甲", "translation": "First" }
        let $params := map { "textid": "KR", "include-source": true() }
        let $document := lxp:pdf-document(map {}, map { "label": "Whole text" }, $rows, $params)
        let $marker := $document//*:marker[@marker-class-name = "export-page-location"]
        let $anchor := $marker/*:basic-link
        return (
            string($anchor),
            string($document//*:retrieve-marker/@retrieve-position),
            string($anchor/@external-destination = ("url('" || string($anchor) || "')"))
        )
};

declare
    %test:assertTrue
    function tests:export-configures-positive-size-limit() as xs:boolean {
        lxp:segment-limit() gt 0
};

declare
    %test:assertError("lxp:too-large")
    function tests:export-rejects-oversized-scope() as empty-sequence() {
        lxp:check-size(map { "segments": (<tei:seg/>, <tei:seg/>) }, xs:positiveInteger(1))
};

declare
    %test:arg('n', 'div')
    %test:assertEquals('<img class="app-logo img-fluid" src="resources/images/hxwd.png" title="TLS"/>')
    function tests:templating-logo($n as xs:string) as node(){
        app:logo(element {$n} {}, $tests:map)
};


declare
    %test:args('CH1a0907_CHANT_016-35a.4')
    %test:assertXPath('$result/@xml:id = "CH1a0907_CHANT_016-35a.4"')
    %test:assertXPath('namespace-uri($result)="http://www.tei-c.org/ns/1.0"')
    function tests:lu-get-seg($seg-id as xs:string) as element() {
    lu:get-seg($seg-id)
    };

declare
    %test:args('CH1a0907_CHANT_016-35a.4')
    %test:assertXPath('//div[@id="chunkrow"]')
    %private
    function tests:tlslib-display-chunk($segid as xs:string) as node(){
    let $targetseg := lu:get-seg($segid)
    , $textid := tokenize($segid, "_")[1]
    , $model := map{"textid" : $textid, "title" : lu:get-title($textid)}
    return
        <div>
        {tlslib:display-chunk($targetseg, $model , 15, 15)}
        </div>
};

declare
    %test:args('CH1a0907')
    %test:assertXPath('$result/*:toc/@textid = "CH1a0907"')
    %test:assertXPath('count($result/*:toc/*:entry) > 0')
    function tests:toc-doc($textid as xs:string) as document-node()? {
        toc:doc($textid)
};

declare
    %test:args('CH1a0907_CHANT_016-35a.4')
    %test:assertEquals('CH1a0907')
    function tests:toc-textid-for-seg($seg-id as xs:string) as xs:string? {
        toc:textid-for-seg($seg-id)
};



declare
    %test:assertTrue
    function tests:export-docx-package() as xs:boolean {
        let $metadata := map {
            "title": "原文", "translation-title": "Translation title", "credit": "A. Translator",
            "date": "1928", "scope": "Displayed page", "url": lxp:segment-url("KR_1")
        }
        let $row := map {
            "id": "KR_1", "source": "中文𠀀", "translation": "A &amp; B",
            "heading": true(), "commentary": true()
        }
        let $bilingual := tests:docx-parts(docx:render($metadata, $row,
            map { "include-source": true(), "include-segid": true() }, "F3FAF0"))
        let $translation-only := tests:docx-parts(docx:render($metadata, $row, map {}, "F3FAF0"))
        let $document := $bilingual("word/document.xml")
        let $relationship := $bilingual("word/_rels/document.xml.rels")//*:Relationship
        let $cells := $document//w:tr/w:tc
        return
            map:size($bilingual) = 4 and
            name($bilingual("[Content_Types].xml")/*) = "Types" and
            name($bilingual("_rels/.rels")/*) = "Relationships" and
            name($bilingual("word/_rels/document.xml.rels")/*) = "Relationships" and
            $bilingual("_rels/.rels")//*:Relationship/@Target = "word/document.xml" and
            $bilingual("[Content_Types].xml")//*:Override/@PartName = "/word/document.xml" and
            $relationship/@Target = $metadata?url and $relationship/@TargetMode = "External" and
            $document//w:hyperlink/@r:id = $relationship/@Id and
            $document//w:t = "Translation by A. Translator · 1928" and
            count($cells) = 2 and count($cells/w:tcPr/w:shd[@w:fill = "F3FAF0"]) = 2 and
            $cells[1]//w:t = "KR_1" and $cells[1]//w:r[w:rPr/w:b]/w:t = "中文𠀀" and
            $cells[2]//w:t = "A &amp; B" and
            empty($translation-only("word/document.xml")//w:tbl) and
            $translation-only("word/document.xml")//w:t = "A &amp; B" and
            not($translation-only("word/document.xml")//w:t = ("中文𠀀", "KR_1"))
};

declare function tests:docx-parts($archive as xs:base64Binary) as map(*) {
    map:merge(compression:unzip($archive, compression:no-filter#3, (),
        function($path, $type, $data, $params) { map:entry($path, $data) }, ()))
};
