package infra

import (
	"crypto/aes"
	"crypto/cipher"
	"crypto/rand"
	"encoding/base64"
	"errors"
	"fmt"
)

// Cipher 使用 AES-256-GCM 加密 vault 中的会话密文。
type Cipher struct {
	aead cipher.AEAD
}

// NewCipher 从 base64（标准编码）密钥构造，密钥必须为 32 字节。
func NewCipher(keyBase64 string) (*Cipher, error) {
	key, err := base64.StdEncoding.DecodeString(keyBase64)
	if err != nil {
		return nil, fmt.Errorf("openclaw vault key 不是合法的 base64：%w", err)
	}
	if len(key) != 32 {
		return nil, errors.New("openclaw vault key 必须是 32 字节（base64 编码后 44 字符）")
	}
	block, err := aes.NewCipher(key)
	if err != nil {
		return nil, err
	}
	aead, err := cipher.NewGCM(block)
	if err != nil {
		return nil, err
	}
	return &Cipher{aead: aead}, nil
}

// Encrypt 返回 nonce||ciphertext。
func (c *Cipher) Encrypt(plain []byte) ([]byte, error) {
	nonce := make([]byte, c.aead.NonceSize())
	if _, err := rand.Read(nonce); err != nil {
		return nil, err
	}
	return c.aead.Seal(nonce, nonce, plain, nil), nil
}

// Decrypt 解开 Encrypt 的输出。
func (c *Cipher) Decrypt(data []byte) ([]byte, error) {
	nonceSize := c.aead.NonceSize()
	if len(data) < nonceSize {
		return nil, errors.New("openclaw vault 密文格式无效")
	}
	nonce, sealed := data[:nonceSize], data[nonceSize:]
	return c.aead.Open(nil, nonce, sealed, nil)
}
