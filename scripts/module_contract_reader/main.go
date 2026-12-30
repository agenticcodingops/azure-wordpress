// contract-reader extracts declared Terraform module interfaces for the contract check.
package main

import (
	"bytes"
	"encoding/json"
	"fmt"
	"os"
	"path/filepath"
	"sort"
	"strings"

	"github.com/hashicorp/hcl/v2"
	"github.com/hashicorp/hcl/v2/ext/typeexpr"
	"github.com/hashicorp/hcl/v2/hclparse"
	"github.com/hashicorp/hcl/v2/hclsyntax"
	hcljson "github.com/hashicorp/hcl/v2/json"
	"github.com/zclconf/go-cty/cty"
	"github.com/zclconf/go-cty/cty/convert"
	ctyjson "github.com/zclconf/go-cty/cty/json"
)

type input struct {
	Type      string          `json:"type"`
	Required  bool            `json:"required"`
	Default   json.RawMessage `json:"default"`
	Sensitive bool            `json:"sensitive"`
}
type output struct {
	Sensitive bool    `json:"sensitive"`
	Type      *string `json:"type,omitempty"`
}
type module struct {
	Inputs  map[string]input  `json:"inputs"`
	Outputs map[string]output `json:"outputs"`
}
type declaration struct {
	kind, name string
	attrs      hcl.Attributes
	range_     hcl.Range
}

var interfaceSchema = &hcl.BodySchema{Blocks: []hcl.BlockHeaderSchema{
	{Type: "variable", LabelNames: []string{"name"}},
	{Type: "output", LabelNames: []string{"name"}},
}}
var fieldSchema = &hcl.BodySchema{Attributes: []hcl.AttributeSchema{
	{Name: "type"}, {Name: "default"}, {Name: "sensitive"},
}}

func overrideFile(name string) bool {
	return name == "override.tf" || name == "override.tf.json" ||
		strings.HasSuffix(name, "_override.tf") || strings.HasSuffix(name, "_override.tf.json")
}

func sourceFiles(directory string) ([]string, []string, error) {
	entries, err := os.ReadDir(directory)
	if err != nil {
		return nil, nil, err
	}
	var normal, overrides []string
	for _, entry := range entries {
		name := entry.Name()
		if entry.IsDir() || strings.HasPrefix(name, ".") ||
			!(strings.HasSuffix(name, ".tf") || strings.HasSuffix(name, ".tf.json")) {
			continue
		}
		if overrideFile(name) {
			overrides = append(overrides, filepath.Join(directory, name))
		} else {
			normal = append(normal, filepath.Join(directory, name))
		}
	}
	sort.Strings(normal)
	sort.Strings(overrides)
	return normal, overrides, nil
}

func boolField(attr *hcl.Attribute) (bool, error) {
	if attr == nil {
		return false, nil
	}
	value, diags := attr.Expr.Value(nil)
	if diags.HasErrors() {
		return false, fmt.Errorf("%s: %s", attr.Range, diags.Error())
	}
	value, err := convert.Convert(value, cty.Bool)
	if err != nil || value.IsNull() || !value.IsKnown() {
		return false, fmt.Errorf("%s: sensitive must be a known non-null boolean: %v", attr.Range, err)
	}
	return value.True(), nil
}

func rawType(attr *hcl.Attribute, sources map[string][]byte) (string, error) {
	if attr == nil {
		return "any", nil
	}
	if !hcljson.IsJSONExpression(attr.Expr) {
		r := attr.Expr.Range()
		return string(r.SliceBytes(sources[r.Filename])), nil
	}
	// A JSON type is a literal string containing native type-constraint text.
	value, diags := attr.Expr.Value(nil)
	if diags.HasErrors() || value.IsNull() || value.Type() != cty.String {
		return "", fmt.Errorf("%s: JSON type must be a literal type-constraint string: %s", attr.Range, diags.Error())
	}
	raw := value.AsString()
	// Validate the complete JSON type expression. Terraform rejects an
	// interpolation-wrapped constraint; never strip it into an accepted one.
	expr, parseDiags := hclsyntax.ParseExpression([]byte(raw), attr.Range.Filename+":type", hcl.InitialPos)
	if parseDiags.HasErrors() {
		return "", fmt.Errorf("%s: %s", attr.Range, parseDiags.Error())
	}
	_, _, typeDiags := typeexpr.TypeConstraintWithDefaults(expr)
	if typeDiags.HasErrors() {
		return "", fmt.Errorf("%s: %s", attr.Range, typeDiags.Error())
	}
	return raw, nil
}

func readModule(directory string) (module, error) {
	result := module{Inputs: map[string]input{}, Outputs: map[string]output{}}
	normal, overrides, err := sourceFiles(directory)
	if err != nil {
		return result, err
	}
	parser := hclparse.NewParser()
	sources := map[string][]byte{}
	decls := map[string]*declaration{}
	for phase, paths := range [][]string{normal, overrides} {
		for _, path := range paths {
			src, err := os.ReadFile(path)
			if err != nil {
				return result, err
			}
			// Normalize physical checkout newlines, never escaped string data.
			src = bytes.ReplaceAll(src, []byte("\r\n"), []byte("\n"))
			sources[path] = src
			var file *hcl.File
			var diags hcl.Diagnostics
			if strings.HasSuffix(path, ".tf.json") {
				file, diags = parser.ParseJSON(src, path)
			} else {
				file, diags = parser.ParseHCL(src, path)
			}
			if diags.HasErrors() {
				return result, fmt.Errorf("%s", diags.Error())
			}
			content, _, diags := file.Body.PartialContent(interfaceSchema)
			if diags.HasErrors() {
				return result, fmt.Errorf("%s", diags.Error())
			}
			for _, block := range content.Blocks {
				fields, _, diags := block.Body.PartialContent(fieldSchema)
				if diags.HasErrors() {
					return result, fmt.Errorf("%s", diags.Error())
				}
				key := block.Type + "." + block.Labels[0]
				prior, exists := decls[key]
				if phase == 0 && exists {
					return result, fmt.Errorf("%s: duplicate %s; first at %s", block.DefRange, key, prior.range_)
				}
				if phase == 1 && !exists {
					return result, fmt.Errorf("%s: missing base declaration for override %s", block.DefRange, key)
				}
				if !exists {
					prior = &declaration{kind: block.Type, name: block.Labels[0], attrs: hcl.Attributes{}, range_: block.DefRange}
					decls[key] = prior
				}
				for name, attr := range fields.Attributes {
					prior.attrs[name] = attr
				}
			}
		}
	}
	keys := make([]string, 0, len(decls))
	for key := range decls {
		keys = append(keys, key)
	}
	sort.Strings(keys)
	for _, key := range keys {
		decl := decls[key]
		sensitive, err := boolField(decl.attrs["sensitive"])
		if err != nil {
			return result, err
		}
		if decl.kind == "output" {
			item := output{Sensitive: sensitive}
			if decl.attrs["type"] != nil {
				t, err := rawType(decl.attrs["type"], sources)
				if err != nil {
					return result, err
				}
				item.Type = &t
			}
			result.Outputs[decl.name] = item
			continue
		}
		typeText, err := rawType(decl.attrs["type"], sources)
		if err != nil {
			return result, err
		}
		defaultJSON := json.RawMessage("null")
		defaultAttr, hasDefault := decl.attrs["default"]
		if hasDefault {
			value, diags := defaultAttr.Expr.Value(nil)
			if diags.HasErrors() {
				return result, fmt.Errorf("%s: %s", defaultAttr.Range, diags.Error())
			}
			encoded, err := ctyjson.Marshal(value, value.Type())
			if err != nil {
				return result, fmt.Errorf("%s: cannot encode exact default: %w", defaultAttr.Range, err)
			}
			defaultJSON = json.RawMessage(encoded)
		}
		result.Inputs[decl.name] = input{Type: typeText, Required: !hasDefault, Default: defaultJSON, Sensitive: sensitive}
	}
	return result, nil
}

func generate(directory string) (map[string]module, error) {
	entries, err := os.ReadDir(directory)
	if err != nil {
		return nil, err
	}
	result := map[string]module{}
	for _, entry := range entries {
		if strings.HasPrefix(entry.Name(), ".") {
			continue
		}
		path := filepath.Join(directory, entry.Name())
		// Match the contributor tool's Path.is_dir behavior: a module directory
		// symlink is still public inventory, while a broken link is an error.
		info, err := os.Stat(path)
		if err != nil {
			return nil, fmt.Errorf("module entry %s: %w", entry.Name(), err)
		}
		if !info.IsDir() {
			continue
		}
		value, err := readModule(path)
		if err != nil {
			return nil, fmt.Errorf("module %s: %w", entry.Name(), err)
		}
		result[entry.Name()] = value
	}
	return result, nil
}

func main() {
	if len(os.Args) != 2 {
		fmt.Fprintln(os.Stderr, "usage: contract-reader MODULESDIR")
		os.Exit(2)
	}
	value, err := generate(os.Args[1])
	if err != nil {
		fmt.Fprintln(os.Stderr, err)
		os.Exit(1)
	}
	encoder := json.NewEncoder(os.Stdout)
	encoder.SetEscapeHTML(false)
	if err := encoder.Encode(value); err != nil {
		fmt.Fprintln(os.Stderr, err)
		os.Exit(1)
	}
}
