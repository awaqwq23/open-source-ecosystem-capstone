package app

import (
	"archive/zip"
	"bytes"
	"context"
	"io"
	"testing"

	"github.com/openwhu/luotopia/server/internal/modules/sub_apps/study-materials/domain"
	"github.com/openwhu/luotopia/server/internal/platform/storage"
)

type memoryStore struct {
	objects map[string][]byte
}

func (m *memoryStore) Put(_ context.Context, object storage.Object) error {
	data, err := io.ReadAll(object.Body)
	object.Body.Close()
	if err != nil {
		return err
	}
	m.objects[object.Key] = data
	return nil
}

func (m *memoryStore) Get(_ context.Context, key string) (storage.Object, error) {
	data, ok := m.objects[key]
	if !ok {
		return storage.Object{}, domain.ErrNotFound
	}
	return storage.Object{Key: key, Size: int64(len(data)), Body: io.NopCloser(bytes.NewReader(data))}, nil
}

func TestExtractCourseBuildsTreeAndUploads(t *testing.T) {
	buffer := new(bytes.Buffer)
	writer := zip.NewWriter(buffer)
	add := func(name, content string) {
		file, err := writer.Create(name)
		if err != nil {
			t.Fatalf("create %s: %v", name, err)
		}
		if _, err := io.WriteString(file, content); err != nil {
			t.Fatalf("write %s: %v", name, err)
		}
	}
	add("专业课/测试/README.md", "# 测试课程")
	add("专业课/测试/课件/1.pdf", "pdf")
	add("专业课/测试/课件/子目录/a.txt", "hello")
	add("专业课/测试/__MACOSX/junk.txt", "junk")
	add("其他/不该出现.txt", "x")
	if err := writer.Close(); err != nil {
		t.Fatal(err)
	}

	reader, err := zip.NewReader(bytes.NewReader(buffer.Bytes()), int64(buffer.Len()))
	if err != nil {
		t.Fatal(err)
	}
	store := &memoryStore{objects: map[string][]byte{}}
	service := &Service{store: store}
	entries, fileCount, totalBytes, readme, err := service.extractCourse(
		context.Background(), reader, domain.SourceCourse{ID: "Test", Path: "专业课/测试"})
	if err != nil {
		t.Fatal(err)
	}
	if fileCount != 3 {
		t.Fatalf("fileCount = %d, want 3", fileCount)
	}
	if totalBytes != int64(len("# 测试课程")+len("pdf")+len("hello")) {
		t.Fatalf("totalBytes = %d", totalBytes)
	}
	if readme != "# 测试课程" {
		t.Fatalf("readme = %q", readme)
	}

	paths := make(map[string]domain.Entry, len(entries))
	for _, entry := range entries {
		paths[entry.Path] = entry
	}
	for _, want := range []string{"README.md", "课件", "课件/1.pdf", "课件/子目录", "课件/子目录/a.txt"} {
		if _, ok := paths[want]; !ok {
			t.Fatalf("missing entry %q", want)
		}
	}
	if paths["课件"].Parent != "" || !paths["课件"].IsDir {
		t.Fatalf("目录条目不正确: %+v", paths["课件"])
	}
	if paths["课件/子目录/a.txt"].Parent != "课件/子目录" {
		t.Fatalf("父路径不正确: %+v", paths["课件/子目录/a.txt"])
	}
	if _, ok := store.objects["study-materials/Test/课件/1.pdf"]; !ok {
		t.Fatalf("文件未上传到对象存储")
	}
}
