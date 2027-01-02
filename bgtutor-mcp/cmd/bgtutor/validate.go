package main

import (
	"errors"
	"fmt"
	"path/filepath"
	"strings"

	"github.com/spf13/cobra"

	"git.buetow.org/bgtutor-mcp/internal/bgtutor"
)

func newValidateCmd() *cobra.Command {
	var mode string
	cmd := &cobra.Command{
		Use:   "validate [ID...]",
		Short: "Check podcast episodes, conversations or citizenship tests (all if no IDs given)",
		RunE: func(cmd *cobra.Command, ids []string) error {
			switch mode {
			case "podcast":
				return validateEpisodes(cmd, ids)
			case "conversation":
				dir, _ := cmd.Flags().GetString("data-dir")
				scenes, err := bgtutor.LoadScenarios(dir)
				if err != nil {
					return err
				}
				cmd.Printf("%d validated conversation scenarios\n", len(scenes))
				return nil
			case "citizenship":
				return validateCitizenship(cmd, ids)
			default:
				return fmt.Errorf("unknown mode %q; choose podcast, conversation or citizenship", mode)
			}
		},
	}
	cmd.Flags().StringVar(&mode, "mode", envOr("BGTUTOR_MODE", "podcast"), "library to validate: podcast, conversation or citizenship (env BGTUTOR_MODE)")
	return cmd
}

func validateEpisodes(cmd *cobra.Command, ids []string) error {
	eps, err := loadEpisodes(cmd, ids)
	if err != nil {
		return err
	}
	if len(eps) == 0 {
		return fmt.Errorf("no podcast episodes found in %q", episodesDir(cmd))
	}
	bad := 0
	for _, ep := range eps {
		if err := reportEpisode(cmd, ep); err != nil {
			return err
		}
		if len(ep.Errors) > 0 {
			bad++
		}
	}
	if bad > 0 {
		return fmt.Errorf("%d of %d episodes have problems", bad, len(eps))
	}
	return nil
}

func validateCitizenship(cmd *cobra.Command, ids []string) error {
	dataDir, _ := cmd.Flags().GetString("data-dir")
	lib := bgtutor.NewCitizenshipLibrary(filepath.Join(dataDir, "citizenship-test"))
	catalog, err := lib.Catalog()
	if err != nil {
		return err
	}
	if len(ids) == 0 {
		for _, test := range catalog.Tests {
			ids = append(ids, test.ID)
		}
	}
	if len(ids) == 0 {
		return fmt.Errorf("no citizenship tests found")
	}
	bad := 0
	for _, id := range ids {
		test, err := lib.Test(id)
		if err != nil {
			if _, writeErr := fmt.Fprintf(cmd.OutOrStdout(), "INVALID %s: %v\n", id, err); writeErr != nil {
				return writeErr
			}
			bad++
			continue
		}
		if _, err := fmt.Fprintf(cmd.OutOrStdout(), "ready   %s (%d questions)\n", id, len(test.Questions)); err != nil {
			return err
		}
	}
	if bad > 0 {
		return fmt.Errorf("%d of %d citizenship tests have problems", bad, len(ids))
	}
	_, err = fmt.Fprintf(cmd.OutOrStdout(), "%d study documents available\n", len(catalog.Materials))
	return err
}

func newPublishCmd() *cobra.Command {
	return &cobra.Command{
		Use:   "publish EPISODE_ID",
		Short: "Validate a draft episode and mark it ready, so the MCP server serves it",
		Args:  cobra.ExactArgs(1),
		RunE: func(cmd *cobra.Command, args []string) error {
			if !bgtutor.ValidEpisodeID(args[0]) {
				return fmt.Errorf("invalid episode id %q", args[0])
			}
			ep, err := bgtutor.Publish(filepath.Join(episodesDir(cmd), args[0]))
			if err != nil {
				return errors.Join(err, reportEpisode(cmd, ep))
			}
			_, err = fmt.Fprintf(cmd.OutOrStdout(), "published %s (%d paragraphs)\n", ep.ID, len(ep.Paragraphs))
			if err != nil {
				return fmt.Errorf("episode published but failed to report success: %w", err)
			}
			return nil
		},
	}
}

// loadEpisodes loads the named episodes, or all of them when ids is empty.
func loadEpisodes(cmd *cobra.Command, ids []string) ([]*bgtutor.Episode, error) {
	dir := episodesDir(cmd)
	if len(ids) == 0 {
		return bgtutor.NewLibrary(dir).Episodes()
	}
	eps := make([]*bgtutor.Episode, 0, len(ids))
	for _, id := range ids {
		if !bgtutor.ValidEpisodeID(id) {
			return nil, fmt.Errorf("invalid episode id %q", id)
		}
		eps = append(eps, bgtutor.LoadEpisode(filepath.Join(dir, id)))
	}
	return eps, nil
}

// reportEpisode writes validation details separately from the content verdict.
func reportEpisode(cmd *cobra.Command, ep *bgtutor.Episode) error {
	out := cmd.OutOrStdout()
	var err error
	switch {
	case len(ep.Errors) > 0:
		_, err = fmt.Fprintf(out, "INVALID %s\n  - %s\n", ep.ID, strings.Join(ep.Errors, "\n  - "))
	case ep.Ready():
		_, err = fmt.Fprintf(out, "ready   %s (%d paragraphs)\n", ep.ID, len(ep.Paragraphs))
	default:
		_, err = fmt.Fprintf(out, "valid   %s (%d paragraphs, status %q; run bgtutor publish %s)\n", ep.ID, len(ep.Paragraphs), ep.Meta.Status, ep.ID)
	}
	return err
}

func episodesDir(cmd *cobra.Command) string {
	dataDir, _ := cmd.Flags().GetString("data-dir")
	return filepath.Join(dataDir, "episodes")
}
