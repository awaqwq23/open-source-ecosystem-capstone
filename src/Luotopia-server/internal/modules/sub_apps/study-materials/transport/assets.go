package transport

import (
	"embed"
	"io/fs"
	"net/http"

	"github.com/gin-gonic/gin"
)

//go:embed assets/pdfjs
var pdfjsAssets embed.FS

// registerPdfJS 提供站内 PDF.js 阅读器，供客户端 WebView 加载。
// 资源随服务端二进制分发，不依赖外部 CDN。
func registerPdfJS(router gin.IRouter) {
	sub, err := fs.Sub(pdfjsAssets, "assets/pdfjs")
	if err != nil {
		return
	}
	router.StaticFS("/assets/pdfjs", http.FS(sub))
}
