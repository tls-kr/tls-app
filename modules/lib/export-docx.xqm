xquery version "3.1";

module namespace docx="http://hxwd.org/lib/export-docx";

import module namespace compression="http://exist-db.org/xquery/compression";

declare namespace w="http://schemas.openxmlformats.org/wordprocessingml/2006/main";
declare namespace r="http://schemas.openxmlformats.org/officeDocument/2006/relationships";

declare variable $docx:mime := "application/vnd.openxmlformats-officedocument.wordprocessingml.document";
declare variable $docx:relationship-base := "http://schemas.openxmlformats.org/officeDocument/2006/relationships/";

declare function docx:entry($path as xs:string, $xml as element()) as element(entry) {
    <entry name="{$path}" type="binary">{
        util:string-to-binary(serialize($xml, map { "method": "xml", "indent": false() }), "UTF-8")
    }</entry>
};

declare function docx:paragraph($text as xs:string, $size as xs:integer, $bold as xs:boolean,
    $fill as xs:string?, $keep-next as xs:boolean) as element(w:p) {
    <w:p>
        <w:pPr>
            {if ($keep-next) then <w:keepNext/> else ()}
            {if ($fill) then <w:shd w:val="clear" w:fill="{$fill}"/> else ()}
            <w:spacing w:after="80"/>
        </w:pPr>
        <w:r>
            <w:rPr>
                {if ($bold) then <w:b/> else ()}
                <w:sz w:val="{$size}"/>
            </w:rPr>
            <w:t xml:space="preserve">{$text}</w:t>
        </w:r>
    </w:p>
};

declare function docx:cell($width as xs:integer, $fill as xs:string?, $paragraphs as element(w:p)+)
    as element(w:tc) {
    <w:tc>
        <w:tcPr>
            <w:tcW w:w="{$width}" w:type="dxa"/>
            {if ($fill) then <w:shd w:val="clear" w:fill="{$fill}"/> else ()}
        </w:tcPr>
        {$paragraphs}
    </w:tc>
};

declare function docx:body($rows as map(*)+, $params as map(*), $commentary-fill as xs:string) as element()+ {
    let $left := 3944
    let $right := 5916
    let $content :=
        for $row in $rows
        let $heading := $row?heading
        let $size := if ($heading) then 26 else 22
        let $fill := $commentary-fill[$row?commentary]
        let $label :=
            if ($params?include-segid) then
                docx:paragraph($row?id, 16, false(), $fill[not($params?include-source)], true())
            else ()
        return
            if ($params?include-source) then
                <w:tr>
                    {docx:cell($left, $fill, ($label, docx:paragraph($row?source, $size, $heading, (), false())))}
                    {docx:cell($right, $fill, docx:paragraph($row?translation, $size, $heading, (), false()))}
                </w:tr>
            else ($label, docx:paragraph($row?translation, $size, $heading, $fill, false()))
    return
        if ($params?include-source) then (
            (: Keep each Word table below its row limit, even for very large export parts. :)
            let $batch-size := 30000
            let $size := count($content)
            for $batch in 0 to (($size - 1) idiv $batch-size)
            return (
                if ($batch gt 0) then <w:p/> else (),
                <w:tbl>
                    <w:tblPr>
                        <w:tblW w:w="{$left + $right}" w:type="dxa"/>
                        <w:tblBorders>
                            <w:insideH w:val="single" w:sz="4" w:color="CCCCCC"/>
                        </w:tblBorders>
                        <w:tblLayout w:type="fixed"/>
                    </w:tblPr>
                    <w:tblGrid><w:gridCol w:w="{$left}"/><w:gridCol w:w="{$right}"/></w:tblGrid>
                    {subsequence($content, $batch * $batch-size + 1, $batch-size)}
                </w:tbl>
            )
        )
        else $content
};

declare function docx:render($metadata as map(*), $rows as map(*)+, $params as map(*),
    $commentary-fill as xs:string) as xs:base64Binary {
    let $credit := string-join((("Translation by " || $metadata?credit)[$metadata?credit != ""], $metadata?date), " · ")
    let $document :=
        <w:document>
            <w:body>
                {docx:paragraph($metadata?title, 36, true(), (), true())}
                {if ($metadata?translation-title) then
                    docx:paragraph($metadata?translation-title, 24, false(), (), true()) else ()}
                {if ($credit) then docx:paragraph($credit, 22, false(), (), true()) else ()}
                {docx:paragraph($metadata?scope, 28, true(), (), true())}
                <w:p>
                    <w:hyperlink r:id="rId1">
                        <w:r><w:rPr><w:color w:val="174B85"/><w:u w:val="single"/></w:rPr><w:t>Source at TLS</w:t></w:r>
                    </w:hyperlink>
                </w:p>
                {docx:body($rows, $params, $commentary-fill)}
                <w:sectPr>
                    <w:pgSz w:w="11906" w:h="16838"/>
                    <w:pgMar w:top="1020" w:right="1020" w:bottom="1020" w:left="1020"
                        w:header="720" w:footer="720" w:gutter="0"/>
                </w:sectPr>
            </w:body>
        </w:document>
    (: Use default namespaces for the package parts so Writer can load the document. :)
    return compression:zip((
        docx:entry("[Content_Types].xml",
            <Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types">
                <Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/>
                <Override PartName="/word/document.xml"
                    ContentType="application/vnd.openxmlformats-officedocument.wordprocessingml.document.main+xml"/>
            </Types>),
        docx:entry("_rels/.rels",
            <Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">
                <Relationship Id="rId1" Type="{$docx:relationship-base}officeDocument" Target="word/document.xml"/>
            </Relationships>),
        docx:entry("word/document.xml", $document),
        docx:entry("word/_rels/document.xml.rels",
            <Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">
                <Relationship Id="rId1" Type="{$docx:relationship-base}hyperlink"
                    Target="{$metadata?url}" TargetMode="External"/>
            </Relationships>)
    ), true())
};
