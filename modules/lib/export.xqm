xquery version "3.1";

(:~
 : Library module for exporting to external formats
 :
 : @author Christian Wittern
 : @date 2024-01-09
 :)

module namespace lxp="http://hxwd.org/lib/export";

import module namespace tu="http://hxwd.org/utils" at "../tlsutils.xql";


import module namespace config="http://hxwd.org/config" at "../config.xqm";

import module namespace lmd="http://hxwd.org/lib/metadata" at "metadata.xqm";
import module namespace lu="http://hxwd.org/lib/utils" at "utils.xqm";
import module namespace lrh="http://hxwd.org/lib/render-html" at "render-html.xqm";
import module namespace ltr="http://hxwd.org/lib/translation" at "translation.xqm";
import module namespace lus="http://hxwd.org/lib/user-settings" at "user-settings.xqm";
import module namespace dbu="http://exist-db.org/xquery/utility/db" at "../db-utility.xqm";

import module namespace toc="http://hxwd.org/lib/toc" at "toc.xqm";

declare namespace fo="http://www.w3.org/1999/XSL/Format";
declare namespace repo="http://exist-db.org/xquery/repo";
declare namespace tei= "http://www.tei-c.org/ns/1.0";
declare namespace tls="http://hxwd.org/ns/1.0";

(:~
 The $map needs to contain a format function, eg
 $format := function($seg, $tr, $map) {
    "|" || $seg || "|" || $tr || "|&#10;"
    }
:)

declare function lxp:process-segs($map){
 let $segs := lu:get-seg-sequence-by-id($map?start-seg-id, $map?end-seg-id)
 return
 (
 for $seg in $segs
 let $s := string-join(lrh:proc-seg($seg, map{'punc' : 'yes'}) ) => normalize-space()
 , $t := ltr:get-translation-seg-by-id($map?trans-id , $seg/@xml:id)[1]
 return $map?format-function($s, $t, map{}) 
 , "&#10;[[https://hxwd.org/textview.html?location=" || $map?start-seg-id || "][" || lmd:get-metadata($segs[1], "title") || "/" || lmd:get-metadata($segs[1], "head") || "]]"
 , "" || ltr:translation-cit-from-id($map?trans-id)
 , "&#10;"
 , "&#10;"
 )
};

declare function lxp:process-all-segs($map){
 let $segs := lu:get-seg-sequence-by-id($map?start-seg-id, $map?end-seg-id)
 , $textid := tokenize($map?start-seg-id, "_")[1]
 , $tr := for $t in ltr:find-translators($textid) return $t/ancestor::tei:TEI
 return
 (
 for $seg in $segs
 let $s := string-join(lrh:proc-seg($seg, map{'punc' : 'yes'}) ) => normalize-space()
 , $sid := $seg/@xml:id
 , $trs := for $ts in $tr//tei:seg[@corresp="#"||$sid]
          let $trid := lmd:get-metadata($ts, "textid")
          , $date := lmd:get-metadata($ts, "date")[1]
          order by $date
          return $ts

 return $map?format-function($s, $trs, map{}) 
 , "&#10;[[https://hxwd.org/textview.html?location=" || $map?start-seg-id || "][" || lmd:get-metadata($segs[1], "title") || "/" || lmd:get-metadata($segs[1], "head") || "]]"
 , "" || ltr:translation-cit-from-id($map?trans-id)
 , "&#10;"
 , "&#10;"
 )
};


(: The dialog and the endpoint use the same source and translation checks. :)
declare function lxp:selection($textid as xs:string, $trid as xs:string) as map(*) {
    if (not(lu:can-create-translation-file())) then
        error(xs:QName("lxp:forbidden"), "Translation downloads require TLS membership.")
    else if (not(matches($textid, "^[A-Za-z0-9_.:\-]+$")) or
        not(matches($trid, "^[A-Za-z0-9_.:\-]+$"))) then
        error(xs:QName("lxp:invalid"), "Invalid text or translation identifier.")
    else
        let $source := (lu:get-doc($textid))[1]
        let $translation := (ltr:get-translation-file($trid))[1]
        return
            if (empty($source/tei:text/tei:body) or
                not(ltr:is-export-translation($translation)) or
                not($translation/tei:teiHeader/tei:fileDesc/tei:sourceDesc//tei:bibl/@corresp = ("#" || $textid))) then
                error(xs:QName("lxp:missing"), "The selected translation or its local source is unavailable.")
            else if (not(ltr:export-allowed($translation))) then
                error(xs:QName("lxp:forbidden"), "The selected translation is unavailable for download.")
            else map { "source": $source, "translation": $translation }
};

declare function lxp:sections($body as element(tei:body)) as element()* {
    toc:walk-divs($body/tei:div, 1)
};

declare function lxp:segment-limit() as xs:positiveInteger {
    let $limit := ($config:get-config//repo:export-pdf/@max-segments)[1]
    return xs:positiveInteger(if ($limit castable as xs:positiveInteger) then $limit else 50000)
};

declare function lxp:check-size($scope as map(*), $limit as xs:positiveInteger) as empty-sequence() {
    if (count(subsequence($scope?segments, 1, $limit + 1)) > $limit) then
        error(xs:QName("lxp:too-large"), "PDF exports are limited to " || $limit ||
            " source segments per file. Download a whole-text part, a smaller section, or the displayed page.")
    else ()
};

declare function lxp:part-count($segments as xs:integer, $limit as xs:positiveInteger) as xs:integer {
    ($segments + $limit - 1) idiv $limit
};

declare function lxp:whole-scope($segments as element(tei:seg)*, $part as item()?, $limit as xs:positiveInteger) as map(*) {
    if (empty($part)) then map { "label": "Whole text", "segments": $segments }
    else
        let $parts := lxp:part-count(count($segments), $limit)
        let $number := if ($part castable as xs:positiveInteger) then xs:integer($part) else ()
        return
            if (empty($number) or $number gt $parts) then
                error(xs:QName("lxp:invalid"), "That PDF part is unavailable. Reopen the export dialog.")
            else
                map {
                    "label": "Whole text · Part " || $number || " of " || $parts,
                    "segments": subsequence($segments, ($number - 1) * $limit + 1, $limit),
                    "file-part": "part-" || $number || "-of-" || $parts
                }
};

declare function lxp:scope($body as element(tei:body), $params as map(*)) as map(*) {
    let $segments := $body//tei:seg[@xml:id]
    return
    if (exists($params?part) and $params?scope != "all") then
        error(xs:QName("lxp:invalid"), "PDF parts are available for whole-text exports.")
    else switch ($params?scope)
        case "all" return lxp:whole-scope($segments, $params?part, lxp:segment-limit())
        case "page" return
            let $start := $segments[@xml:id = $params?start][1]
            let $end := $segments[@xml:id = $params?end][1]
            return
                if (empty($start) or empty($end) or $end << $start) then
                    error(xs:QName("lxp:invalid"), "The displayed page has an invalid segment range. Reload the text and try again.")
                else map {
                    "label": "Displayed page",
                    "segments": $segments[not(. << $start or . >> $end)]
                }
        case "section" return
            let $entry := lxp:sections($body)[(@first-seg || ":" || @level) = $params?section][1]
            let $start := $segments[@xml:id = $entry/@first-seg][1]
            let $division := $start/ancestor::tei:div[count(ancestor::tei:div) + 1 = $entry/@level]
            return
                if (empty($division)) then error(xs:QName("lxp:invalid"), "The selected section is unavailable. Reopen the export dialog.")
                else map {
                    "label": string($entry/@title),
                    "segments": $division//tei:seg[@xml:id]
                }
        default return error(xs:QName("lxp:invalid"), "Choose a valid export scope.")
};

(: Match the commentary background used by the text view. :)
declare variable $lxp:commentary-background := "#f3faf0";

declare function lxp:rows($scope as map(*), $translation as element(tei:TEI), $params as map(*)) as map(*)* {
    let $index := map:merge(
        for $segment in $translation/tei:text/tei:body//tei:seg[@corresp]
        let $ref := string($segment/@corresp)
        where starts-with($ref, "#")
        return map:entry(substring($ref, 2), $segment),
        map { "duplicates": "use-first" }
    )
    for $segment in $scope?segments
    let $id := string($segment/@xml:id)
    let $translation-segment := $index($id)
    let $translated := normalize-space(string-join(lrh:tr-seg($translation-segment, map {}) ! string(.)))
    where $params?include-source or $translated != ""
    return map {
        "id": $id,
        "segment": $segment,
        "heading": exists(($segment, $translation-segment)/ancestor::tei:head),
        "commentary": ($segment/@type, $translation-segment/@type,
                        ($segment, $translation-segment)/ancestor::tei:div/@type) = ("comm", "commentary"),
        "source": if ($params?include-source) then
            normalize-space(string-join(lrh:proc-seg($segment, map { "punc": true() }) ! string(.)))
            else "",
        "translation": $translated
    }
};

(: Select the Han fonts explicitly. FOP 2.8 can map supplementary glyphs
 : incorrectly if they fall through the same font as the BMP Han glyphs. :)
declare function lxp:pdf-text($value as xs:string) as item()* {
    for $part in analyze-string($value, "(\p{Co}+)|([𠀀-𿿽]+)|([⺀-鿿豈-﫿]+)")/*
    return
        if ($part/fn:group[@nr = "1"]) then
            for $codepoint in string-to-codepoints($part)
            return "[private-use character " || $codepoint || "]"
        else if ($part/fn:group[@nr = "2"]) then
            <fo:inline font-family="TLS Han B">{string($part)}</fo:inline>
        else if ($part/fn:group[@nr = "3"]) then
            <fo:inline font-family="TLS Han A">{string($part)}</fo:inline>
        else text {string($part)}
};

(: The destination is the first row actually printed within each division.
 : Translation-only exports may omit the division's opening segments. :)
declare function lxp:bookmarks($divisions as element(tei:div)*, $segments as element(tei:seg)*) as element(fo:bookmark)* {
    if (empty($segments)) then ()
    else
        for $division in $divisions
        let $last := ($division//tei:seg[@xml:id])[last()]
        where exists($last) and not($segments[last()] << $division or $segments[1] >> $last)
        let $within := $segments[. >> $division and not(. >> $last)]
        where exists($within)
        let $title := normalize-space(string($division/tei:head[1]))
        let $children := lxp:bookmarks($division/tei:div, $within)
        return
            if ($title = "") then $children
            else <fo:bookmark internal-destination="seg-{$within[1]/@xml:id}" starting-state="hide">
                <fo:bookmark-title>{$title}</fo:bookmark-title>
                {$children}
            </fo:bookmark>
};

declare function lxp:row-label($row as map(*), $params as map(*)) as element(fo:block)? {
    if ($params?include-segid) then
        <fo:block font-size="8pt" color="#46564a" keep-with-next.within-page="always">{$row?id}</fo:block>
    else ()
};

declare function lxp:parallel-columns() as element(fo:table-column)+ {
    (
        <fo:table-column column-width="proportional-column-width(2)"/>,
        <fo:table-column column-width="proportional-column-width(3)"/>
    )
};

declare function lxp:row-text($text as xs:string, $row as map(*)) as element(fo:block) {
    <fo:block>{
        if ($row?heading) then (
            attribute font-size {"13pt"},
            attribute font-weight {"bold"}
        ) else (),
        lxp:pdf-text($text)
    }</fo:block>
};

declare function lxp:cell-style($row as map(*)) as attribute()* {
    (
        if ($row?commentary) then attribute background-color {$lxp:commentary-background} else (),
        if ($row?heading) then attribute padding-top {"9pt"} else ()
    )
};

declare function lxp:pdf-body($rows as map(*)*, $params as map(*)) as element()* {
    if ($params?include-source) then
        <fo:table table-layout="fixed" width="100%">
            {lxp:parallel-columns()}
            <fo:table-body>{
                for $row in $rows
                return <fo:table-row>
                    <fo:table-cell padding="4pt" border-top="0.5pt solid #ccc">
                        {lxp:cell-style($row)}
                        <fo:block id="seg-{$row?id}">
                            {lxp:row-label($row, $params)}
                            {lxp:row-text($row?source, $row)}
                        </fo:block>
                    </fo:table-cell>
                    <fo:table-cell padding="4pt" border-top="0.5pt solid #ccc">
                        {lxp:cell-style($row)}
                        {lxp:row-text($row?translation, $row)}
                    </fo:table-cell>
                </fo:table-row>
            }</fo:table-body>
        </fo:table>
    else
        for $row in $rows
        return <fo:block id="seg-{$row?id}" space-after="5pt">{
            if ($row?commentary) then attribute background-color {$lxp:commentary-background} else (),
            if ($row?heading) then attribute space-before {"6pt"} else (),
            lxp:row-label($row, $params),
            lxp:row-text($row?translation, $row)
        }</fo:block>
};

declare function lxp:translation-date($translation as element(tei:TEI)?) as xs:string? {
    let $catalog-date := string(try { lmd:get-metadata($translation, "date")[1] } catch * { () })
    return
        if (not($catalog-date = ("", "9999"))) then $catalog-date
        else
            let $creation := lmd:get-metadata($translation, "date-node")[1]
            let $recorded := normalize-space(string(($creation/@when, $creation)[1]))
            return analyze-string($recorded, "^\d{4}(-\d{2}-\d{2})?")/fn:match/string()
};

declare function lxp:running-header($credit as xs:string, $date as xs:string?, $bilingual as xs:boolean) as element(fo:static-content) {
    let $label := string-join(($credit[. != ""], $date), " · ")
    let $translation := lxp:pdf-text(($label[. != ""], "Translation")[1])
    return
        <fo:static-content flow-name="xsl-region-before">
            <fo:block font-size="9pt" color="#46564a" border-bottom="0.5pt solid #ccc">
                {if ($bilingual) then
                    <fo:table table-layout="fixed" width="100%">
                        {lxp:parallel-columns()}
                        <fo:table-body>
                            <fo:table-row>
                                <fo:table-cell padding="4pt"><fo:block>{lxp:pdf-text("原文")}</fo:block></fo:table-cell>
                                <fo:table-cell padding="4pt"><fo:block>{$translation}</fo:block></fo:table-cell>
                            </fo:table-row>
                        </fo:table-body>
                    </fo:table>
                else <fo:block padding-bottom="4pt">{$translation}</fo:block>}
            </fo:block>
        </fo:static-content>
};

declare function lxp:pdf-document($selection as map(*), $scope as map(*), $rows as map(*)+, $params as map(*)) as element(fo:root) {
    let $title := (lmd:get-metadata($selection?source, "title"), $params?textid)[1]
    let $translation-title := lmd:get-metadata($selection?translation, "title")
    let $credit := string-join(lmd:get-metadata($selection?translation, "resp") ! normalize-space(.), ", ")
    let $header := lxp:running-header($credit, lxp:translation-date($selection?translation), boolean($params?include-source))
    let $url := "https://hxwd.org/textview.html?location=" || encode-for-uri($scope?segments[1]/@xml:id)
    let $bookmarks := lxp:bookmarks($selection?source/tei:text/tei:body/tei:div, $rows?segment)
    let $batch-size := 3000
    return
        <fo:root font-family="TLS Latin, TLS Han A, TLS Han B">
            <fo:layout-master-set>
                <fo:simple-page-master master-name="export" page-width="210mm" page-height="297mm" margin="18mm">
                    <fo:region-body margin-top="14mm" margin-bottom="10mm"/>
                    <fo:region-before extent="12mm"/>
                    <fo:region-after extent="7mm"/>
                </fo:simple-page-master>
            </fo:layout-master-set>
            {if (exists($bookmarks)) then <fo:bookmark-tree>{$bookmarks}</fo:bookmark-tree> else ()}
            {for $start in 1 to count($rows)
             where ($start - 1) mod $batch-size = 0
             return
                <fo:page-sequence master-reference="export" force-page-count="no-force">
                    {$header}
                    <fo:static-content flow-name="xsl-region-after">
                        <fo:block text-align="end" font-size="9pt"><fo:page-number/></fo:block>
                    </fo:static-content>
                    <fo:flow flow-name="xsl-region-body" font-size="10pt" line-height="1.4">
                        {if ($start = 1) then (
                            <fo:block font-size="18pt" font-weight="bold" space-after="8pt">{lxp:pdf-text($title)}</fo:block>,
                            if ($translation-title) then <fo:block>{lxp:pdf-text($translation-title)}</fo:block> else (),
                            if ($credit) then <fo:block>{lxp:pdf-text("Translation by " || $credit)}</fo:block> else (),
                            <fo:block font-size="14pt" font-weight="bold" space-before="8pt">{lxp:pdf-text($scope?label)}</fo:block>,
                            <fo:block space-after="10pt">
                                <fo:basic-link color="#174b85" external-destination="url('{$url}')">Source at TLS</fo:basic-link>
                            </fo:block>
                        ) else ()}
                        {lxp:pdf-body(subsequence($rows, $start, $batch-size), $params)}
                    </fo:flow>
                </fo:page-sequence>
            }
        </fo:root>
};

declare function lxp:pdf($document as element(fo:root), $fonts as element()?) as xs:base64Binary {
    let $render := function-lookup(QName("http://exist-db.org/xquery/xslfo", "render"), 4)
    return
        if (empty($render) or
            not(every $font in ($fonts/@latin, $fonts/@han-a, $fonts/@han-b)
                satisfies starts-with($font, "file:/")) or
            count(($fonts/@latin, $fonts/@han-a, $fonts/@han-b)) != 3) then
            error(xs:QName("lxp:renderer"), "PDF export is unavailable. The server PDF renderer or its fonts are unconfigured.")
        else
            let $fop :=
                <fop version="1.0">
                    <strict-configuration>true</strict-configuration>
                    <use-cache>false</use-cache>
                    <renderers><renderer mime="application/pdf"><fonts>{
                        for $name in ("latin", "han-a", "han-b")
                        let $family := map { "latin": "TLS Latin", "han-a": "TLS Han A", "han-b": "TLS Han B" }($name)
                        return <font embed-url="{$fonts/@*[local-name() = $name]}" simulate-style="true">
                            <font-triplet name="{$family}" style="normal" weight="normal"/>
                            <font-triplet name="{$family}" style="normal" weight="bold"/>
                        </font>
                    }</fonts></renderer></renderers>
                </fop>
            return try {
                $render($document, "application/pdf", (), $fop)
            } catch * {
                util:log("error", "Translation PDF generation failed: " || $err:description),
                error(xs:QName("lxp:renderer"), "The server could not generate the PDF. Try again or select a smaller section.")
            }
};

declare function lxp:export($params as map(*)) as empty-sequence() {
    response:set-header("Cache-Control", "private, no-store"),
    try {
        if (sm:id()//sm:real/sm:username = "guest") then
            error(xs:QName("lxp:unauthenticated"), "Sign in to download a translation.")
        else if (not(lu:can-create-translation-file())) then
            error(xs:QName("lxp:forbidden"), "Translation downloads require TLS membership.")
        else
            let $selection := lxp:selection(string($params?textid), string($params?trid))
            let $scope := lxp:scope($selection?source/tei:text/tei:body, $params)
            return (
                lxp:check-size($scope, lxp:segment-limit()),
                let $rows := lxp:rows($scope, $selection?translation, $params)
                return if (empty($rows)) then
                    error(xs:QName("lxp:empty"), "There is no translation in this scope. Choose another scope or include Chinese text.")
                else
                    let $pdf := lxp:pdf(lxp:pdf-document($selection, $scope, $rows, $params), $config:get-config//repo:export-pdf)
                    let $filename := replace(string-join(($params?textid, $params?trid, $params?scope, $scope?file-part), "-"), "[^A-Za-z0-9_.\-]", "_") || ".pdf"
                    return (
                        response:set-header("Content-Disposition", 'attachment; filename="' || $filename || '"'),
                        response:stream-binary($pdf, "application/pdf", ())
                    )
            )
    } catch lxp:invalid { lxp:response-error(400, $err:description) }
      catch lxp:unauthenticated { lxp:response-error(401, $err:description) }
      catch lxp:forbidden { lxp:response-error(403, $err:description) }
      catch lxp:missing { lxp:response-error(404, $err:description) }
      catch lxp:empty | lxp:too-large { lxp:response-error(422, $err:description) }
      catch lxp:renderer { lxp:response-error(503, $err:description) }
      catch * {
          util:log("error", "Translation export failed: " || $err:description),
          lxp:response-error(500, "The translation could not be exported.")
      }
};

declare function lxp:response-error($status as xs:integer, $message as xs:string) as empty-sequence() {
    response:set-status-code($status),
    response:stream-binary(util:string-to-binary($message), "text/plain; charset=UTF-8", ())
};
