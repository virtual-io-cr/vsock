.PHONY: help build test spec benchmark lint format format-check check clean

# Default target
help:
	@echo "VSock Makefile"
	@echo ""
	@echo "Available targets:"
	@echo "  make build         - Build the project"
	@echo "  make test          - Run tests"
	@echo "  make benchmark     - Run benchmarks"
	@echo "  make lint          - Run linter (ameba)"
	@echo "  make format        - Format code"
	@echo "  make format-check  - Check code formatting"
	@echo "  make check         - Run all checks (format, lint, test)"
	@echo "  make clean         - Remove build artifacts"
	@echo ""

# Build the project
build:
	@echo "Building VSock..."
	@crystal build src/vsock.cr

# Run tests
test: spec

spec:
	@echo "Running tests..."
	@crystal spec

# Run benchmarks
benchmark:
	@echo "Running benchmarks..."
	@crystal run --release benchmark/benchmark.cr

# Run linter
lint:
	@echo "Running ameba linter..."
	@ameba

# Format code
format:
	@echo "Formatting code..."
	@crystal tool format src/ spec/ benchmark/

# Check formatting
format-check:
	@echo "Checking code formatting..."
	@crystal tool format --check src/ spec/ benchmark/

# Run all checks
check: format-check lint test
	@echo ""
	@echo "✓ All checks passed!"

# Clean build artifacts
clean:
	@echo "Cleaning build artifacts..."
	@rm -f vsock
	@rm -rf .crystal
	@rm -f benchmark/*_bin
	@rm -f benchmark/*.dwarf
	@echo "✓ Clean complete!"
