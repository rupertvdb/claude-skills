// Optional helper. PLANTED: reads two settings nobody documented.
package main

import (
	"fmt"
	"os"
)

func main() {
	dir := os.Getenv("EXPORT_ROOT")
	mode, ok := os.LookupEnv("EXPORT_MODE")
	fmt.Println(dir, mode, ok)
}
