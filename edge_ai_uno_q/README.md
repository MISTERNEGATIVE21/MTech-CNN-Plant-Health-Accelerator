# Edge AI Plant Health Detection on Arduino UNO Q (`edge_ai_uno_q`)

Containerized **LiteRT (`ai-edge-litert`)** inference suite for real-time **Cotton Plant Leaf Disease Detection** (`Healthy` vs `Unhealthy`) on edge hardware such as the **Arduino UNO Q**, supporting:
- **Flask Web UI** (`src/object-detection.py`) — Upload leaf images, dynamically switch among all 9 `.tflite` models, auto-handle RGB888 / RGB565 / Grayscale + Float32 / UInt8 / Int8 input quantization, and inspect prediction confidence.
- **Headless Camera Feed** (`src/camera_feed.py`) — Continuous OpenCV USB camera (`/dev/video0`) inference loop for embedded deployment.
- **Desktop Tkinter GUI** (`src/gui_app.py`) — Local workstation GUI tester using TensorFlow Lite Interpreter.

---

## Quantized & Float32 Model Zoo (`models/`)

| Model | Precision | File | Size (Bytes) | Human Size |
|---|---|---|---|---|
| **VGG16** | Float32 | `vgg16_model.tflite` | 59,394,400 | 56.6 MiB |
| **VGG16** | INT8 | `vgg16_model_int8.tflite` | 14,978,256 | 14.3 MiB |
| **Custom CNN** | Float32 | `custom_cnn_model.tflite` | 17,158,192 | 16.4 MiB |
| **MobileNetV2** | Float32 | `mobilenetv2_model.tflite` | 9,453,696 | 9.0 MiB |
| **MobileNetV2** | INT8 | `mobilenetv2_model_int8.tflite` | 2,813,864 | 2.7 MiB |
| **ESP32 QNN** | Float32 | `esp32_qnn_model.tflite` | 319,864 | 312.4 KiB |
| **ESP32 QNN** | INT8 | `esp32_qnn_model_int8.tflite` | 132,440 | 129.3 KiB |
| **GhostNet-Lite** | Float32 | `ghostnet_lite_model.tflite` | 21,676 | 21.2 KiB |
| **GhostNet-Lite** | INT8 | `ghostnet_lite_model_int8.tflite` | 16,368 | 16.0 KiB |

---

## Quickstart

### 1. Docker Deployment (Arduino UNO Q / Linux)

```bash
cd edge_ai_uno_q

# Build image
docker build -t uno-q-edge-ai .

# Run Flask Web UI on http://localhost:5000
docker run --rm -p 5000:5000 uno-q-edge-ai

# Run headless USB camera inference (/dev/video0)
docker run --rm --device /dev/video0:/dev/video0 -it uno-q-edge-ai python -u src/camera_feed.py
```

### 2. Local Python Execution

```bash
cd edge_ai_uno_q
pip install -r requirements.txt

# Flask Web UI
python3 src/object-detection.py

# Headless camera loop with INT8 MobileNetV2
python3 src/camera_feed.py --model models/mobilenetv2_model_int8.tflite

# Desktop Tkinter GUI (requires tensorflow & pillow)
python3 src/gui_app.py
```
