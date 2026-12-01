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
        let $commentary := $document//*:table-row[*:table-cell/*:block/@id = "seg-KR_2"]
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

