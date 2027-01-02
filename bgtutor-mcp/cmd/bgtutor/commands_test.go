package main

import (
	"bytes"
	"context"
	"errors"
	"fmt"
	"io"
	"os"
	"path/filepath"
	"strings"
	"testing"
	"time"

	"github.com/spf13/cobra"
)

func execute(t *testing.T, cmd *cobra.Command, dir string, args ...string) (string, error) {
	t.Helper()
	var output bytes.Buffer
	cmd.SetOut(&output)
	cmd.SetErr(&output)
	cmd.SilenceUsage = true
	cmd.Flags().String("data-dir", dir, "")
	cmd.SetArgs(args)
	err := cmd.Execute()
	return output.String(), err
}

func TestValidateEpisodes(t *testing.T) {
	t.Setenv("BGTUTOR_MODE", "podcast")
	empty := t.TempDir()
	for _, dir := range []string{empty, filepath.Join(empty, "missing")} {
		if _, err := execute(t, newValidateCmd(), dir); err == nil {
			t.Errorf("%s unexpectedly passed", dir)
		}
	}
	out, err := execute(t, newValidateCmd(), "../../data")
	if err != nil || !strings.Contains(out, "001-cooking-basics (9 paragraphs)") {
		t.Fatalf("sample: %q, %v", out, err)
	}
	for _, id := range []string{"unknown", "invalid id"} {
		if _, err := execute(t, newValidateCmd(), empty, id); err == nil {
			t.Errorf("accepted %q", id)
		}
	}
}

func TestPublishDraft(t *testing.T) {
	dir := t.TempDir()
	draft := filepath.Join(dir, "episodes", "001-draft")
	if err := os.MkdirAll(draft, 0755); err != nil {
		t.Fatal(err)
	}
	write(t, filepath.Join(draft, "meta.json"), `{"format_version":1,"title":"example","status":"draft"}`)
	if _, err := execute(t, newPublishCmd(), dir, "001-draft"); err == nil {
		t.Fatal("published incomplete episode")
	}
	data, err := os.ReadFile("../../data/episodes/001-cooking-basics/paragraphs.json")
	if err != nil {
		t.Fatal(err)
	}
	write(t, filepath.Join(draft, "paragraphs.json"), string(data))
	if out, err := execute(t, newPublishCmd(), dir, "001-draft"); err != nil || !strings.Contains(out, "published 001-draft") {
		t.Fatalf("publish: %q %v", out, err)
	}
	if out, err := execute(t, newValidateCmd(), dir, "--mode=podcast", "001-draft"); err != nil || !strings.Contains(out, "ready") {
		t.Fatalf("validate: %q %v", out, err)
	}
}

func write(t *testing.T, path, data string) {
	t.Helper()
	if err := os.WriteFile(path, []byte(data), 0600); err != nil {
		t.Fatal(err)
	}
}

func TestValidateCitizenship(t *testing.T) {
	dir := t.TempDir()
	root := filepath.Join(dir, "citizenship-test")
	if err := os.Mkdir(root, 0755); err != nil {
		t.Fatal(err)
	}
	validate := func(ids ...string) (string, error) {
		return execute(t, newValidateCmd(), dir, append([]string{"--mode=citizenship"}, ids...)...)
	}
	if _, err := validate(); err == nil {
		t.Fatal("empty catalog accepted")
	}
	paper := "# Test\n## Reading\nPassage\n"
	for i := 1; i <= 20; i++ {
		paper += fmt.Sprintf("**%d. Test**\nА) a\nБ) b\nВ) c\nГ) d\n", i)
	}
	if err := os.Mkdir(filepath.Join(root, "practice"), 0755); err != nil {
		t.Fatal(err)
	}
	write(t, filepath.Join(root, "practice", "test-ok.md"), paper+"## Отговори и обяснения\n|"+strings.Repeat("Б|", 20))
	write(t, filepath.Join(root, "bad.json"), "{}")
	if out, err := validate(); err == nil || !strings.Contains(out, "INVALID bad") || !strings.Contains(err.Error(), "1 of 2") {
		t.Fatalf("%q %v", out, err)
	}
	if out, err := validate("practice/test-ok"); err != nil || !strings.Contains(out, "20 questions") || !strings.Contains(out, "0 study documents") {
		t.Fatalf("%q %v", out, err)
	}
}

func TestHTTPServerConfiguration(t *testing.T) {
	dir := t.TempDir()
	for _, addr := range []string{"localhost:0", "127.0.0.1:0", "[::1]:0"} {
		srv, err := newHTTPServer(dir, addr, "", "citizenship")
		if err != nil || srv.Addr != addr || srv.Handler == nil || srv.ReadHeaderTimeout <= 0 {
			t.Errorf("invalid local configuration %s: %v", addr, err)
		}
	}
	for _, args := range [][4]string{{dir, ":0", "", "podcast"}, {dir, "invalid", "", "podcast"}, {dir, "localhost:0", "", "other"}, {filepath.Join(dir, "missing"), "localhost:0", "", "podcast"}} {
		if srv, err := newHTTPServer(args[0], args[1], args[2], args[3]); srv != nil || err == nil {
			t.Errorf("accepted %v", args)
		}
	}
}

// An already-cancelled parent must reach shutdown even if the listener
// starts just after the cancellation signal.
func TestServeCancelled(t *testing.T) {
	ctx, cancel := context.WithCancel(t.Context())
	cancel()
	dir := t.TempDir()
	done := make(chan error, 1)
	go func() { done <- serve(ctx, dir, "127.0.0.1:0", "", "podcast") }()
	select {
	case err := <-done:
		if err != nil {
			t.Fatalf("shutdown: %v", err)
		}
	case <-time.After(5 * time.Second):
		t.Fatal("server ignored cancellation")
	}
}

func TestValidateOutputFailure(t *testing.T) {
	cmd := newValidateCmd()
	cmd.Flags().String("data-dir", "../../data", "")
	cmd.SetArgs([]string{"--mode=podcast"})
	cmd.SilenceUsage = true
	cmd.SilenceErrors = true
	cmd.SetOut(failedOutput{})
	if err := cmd.Execute(); !errors.Is(err, io.ErrClosedPipe) {
		t.Fatalf("expected output error, got %v", err)
	}
}

type failedOutput struct{}

func (failedOutput) Write([]byte) (int, error) { return 0, io.ErrClosedPipe }
