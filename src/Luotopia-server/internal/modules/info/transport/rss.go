package transport

import (
	"encoding/xml"
	"strings"
	"time"

	"github.com/openwhu/luotopia/server/internal/modules/info/domain"
)

func renderFeedXML(feed domain.Feed, articles []domain.Article, feedURL string) string {
	var builder strings.Builder
	builder.WriteString(`<?xml version="1.0" encoding="UTF-8"?>` + "\n")
	builder.WriteString(`<rss version="2.0" xmlns:content="http://purl.org/rss/1.0/modules/content/" xmlns:atom="http://www.w3.org/2005/Atom">` + "\n")
	builder.WriteString("<channel>\n")
	writeTextElement(&builder, "title", feed.Name)
	link := feed.WebsiteURL
	if link == "" {
		link = feedURL
	}
	writeTextElement(&builder, "link", link)
	writeTextElement(&builder, "description", feed.Description)
	writeTextElement(&builder, "generator", "Luotopia Info")
	writeTextElement(&builder, "lastBuildDate", time.Now().UTC().Format(time.RFC1123Z))
	builder.WriteString(`<atom:link href="` + xmlEscape(feedURL) + `" rel="self" type="application/rss+xml"/>` + "\n")

	for _, article := range articles {
		builder.WriteString("<item>\n")
		writeTextElement(&builder, "title", article.Title)
		writeTextElement(&builder, "link", article.Link)
		switch {
		case article.GUID != "":
			builder.WriteString(`<guid isPermaLink="false">` + xmlEscape(article.GUID) + `</guid>` + "\n")
		case article.Link != "":
			builder.WriteString(`<guid isPermaLink="true">` + xmlEscape(article.Link) + `</guid>` + "\n")
		}
		if !article.PublishedAt.IsZero() {
			writeTextElement(&builder, "pubDate", article.PublishedAt.Format(time.RFC1123Z))
		}
		if article.Author != "" {
			writeTextElement(&builder, "author", article.Author)
		}
		if article.Summary != "" {
			builder.WriteString("<description>" + cdata(article.Summary) + "</description>\n")
		}
		if article.ContentHTML != "" {
			builder.WriteString("<content:encoded>" + cdata(article.ContentHTML) + "</content:encoded>\n")
		}
		builder.WriteString("</item>\n")
	}
	builder.WriteString("</channel>\n</rss>\n")
	return builder.String()
}

func writeTextElement(builder *strings.Builder, name, value string) {
	builder.WriteString("<" + name + ">" + xmlEscape(value) + "</" + name + ">\n")
}

func xmlEscape(value string) string {
	var builder strings.Builder
	_ = xml.EscapeText(&builder, []byte(value))
	return builder.String()
}

func cdata(value string) string {
	return "<![CDATA[" + strings.ReplaceAll(value, "]]>", "]]]]><![CDATA[>") + "]]>"
}
