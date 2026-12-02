# Python 3.10 slim base image (compatible with Debian Bookworm & ARM64/x86_64)
FROM python:3.10-slim

# Set working directory
WORKDIR /usr/src/app

# Install Python dependencies first for layer caching
COPY requirements.txt requirements.txt
RUN pip3 install --no-cache-dir -r requirements.txt

# Copy application source and TFLite models
COPY . ./

# Enable udevd for dynamic USB camera devices
ENV UDEV=1

# Expose Flask Web UI port
EXPOSE 5000

# Default entrypoint runs the Flask Web UI (override for headless camera_feed.py)
CMD ["python", "-u", "src/object-detection.py"]
