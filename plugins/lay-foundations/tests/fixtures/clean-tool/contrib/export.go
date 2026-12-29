// Optional helper: copies the notes file into an export folder.
package main

import (
	"fmt"
	"os"
)

func main() {
	dir := os.Getenv("EXPORT_DIR")
	file, ok := os.LookupEnv("NOTES_FILE")
	fmt.Println(dir, file, ok)
}
