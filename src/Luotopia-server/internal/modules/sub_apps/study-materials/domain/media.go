package domain

import "strings"

var contentTypes = map[string]string{
	"pdf":      "application/pdf",
	"md":       "text/markdown; charset=utf-8",
	"markdown": "text/markdown; charset=utf-8",
	"txt":      "text/plain; charset=utf-8",
	"csv":      "text/csv; charset=utf-8",
	"json":     "application/json",
	"xml":      "application/xml",
	"css":      "text/css; charset=utf-8",
	"js":       "text/javascript; charset=utf-8",
	"ipynb":    "application/json",
	"htm":      "text/html; charset=utf-8",
	"html":     "text/html; charset=utf-8",
	"jpg":      "image/jpeg",
	"jpeg":     "image/jpeg",
	"png":      "image/png",
	"gif":      "image/gif",
	"bmp":      "image/bmp",
	"webp":     "image/webp",
	"svg":      "image/svg+xml",
	"ico":      "image/x-icon",
	"zip":      "application/zip",
	"rar":      "application/vnd.rar",
	"gz":       "application/gzip",
	"7z":       "application/x-7z-compressed",
	"doc":      "application/msword",
	"docx":     "application/vnd.openxmlformats-officedocument.wordprocessingml.document",
	"ppt":      "application/vnd.ms-powerpoint",
	"pptx":     "application/vnd.openxmlformats-officedocument.presentationml.presentation",
	"xls":      "application/vnd.ms-excel",
	"xlsx":     "application/vnd.openxmlformats-officedocument.spreadsheetml.sheet",
	"swf":      "application/x-shockwave-flash",
	"wrl":      "model/vrml",
	"dwg":      "application/acad",
	"tex":      "application/x-tex",
	"caj":      "application/octet-stream",
	"m":        "text/plain; charset=utf-8",
	"py":       "text/x-python; charset=utf-8",
	"cpp":      "text/x-c++src; charset=utf-8",
	"c":        "text/x-csrc; charset=utf-8",
	"h":        "text/x-chdr; charset=utf-8",
	"cs":       "text/x-csharp; charset=utf-8",
	"java":     "text/x-java-source; charset=utf-8",
	"v":        "text/plain; charset=utf-8",
	"asm":      "text/plain; charset=utf-8",
}

// ContentType 按扩展名返回 MIME 类型，未知类型按二进制下载处理。
func ContentType(name string) string {
	ext := strings.ToLower(strings.TrimPrefix(extension(name), "."))
	if value, ok := contentTypes[ext]; ok {
		return value
	}
	return "application/octet-stream"
}

// InlinePreview 表示该类型可以在客户端内直接预览，其余类型按附件下载。
func InlinePreview(name string) bool {
	ext := strings.ToLower(strings.TrimPrefix(extension(name), "."))
	switch ext {
	case "pdf", "md", "markdown", "txt", "jpg", "jpeg", "png", "gif", "bmp", "webp", "csv":
		return true
	}
	return false
}

func extension(name string) string {
	if index := strings.LastIndex(name, "."); index >= 0 {
		return name[index:]
	}
	return ""
}
