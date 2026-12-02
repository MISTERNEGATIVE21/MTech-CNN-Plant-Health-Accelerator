import argparse
import time
import cv2
import numpy as np
import os
import base64
import glob
from flask import Flask, render_template_string, request, redirect, url_for
from ai_edge_litert.interpreter import Interpreter
from werkzeug.utils import secure_filename

BASE_DIR = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
DEFAULT_LABELS = os.path.join(BASE_DIR, 'src', 'labels.txt')

app = Flask(__name__)
app.config['UPLOAD_FOLDER'] = os.path.join(BASE_DIR, 'uploads')
app.config['MODELS_FOLDER'] = os.path.join(BASE_DIR, 'models')
os.makedirs(app.config['UPLOAD_FOLDER'], exist_ok=True)

# Global variables
interpreter = None
input_details = None
output_details = None
labels = {}
current_model_name = ""
current_image_path = None

def load_labels(file_path):
    with open(file_path, 'r') as f:
        return {i: line.strip() for i, line in enumerate(f.readlines())}

def get_available_models():
    files = glob.glob(os.path.join(app.config['MODELS_FOLDER'], '*.tflite'))
    return [os.path.basename(f) for f in files]

def init_model(model_name, label_path):
    global interpreter, input_details, output_details, labels, current_model_name
    try:
        model_path = os.path.join(app.config['MODELS_FOLDER'], model_name)
        if not os.path.exists(model_path):
             if os.path.exists(model_name):
                 model_path = model_name
             else:
                 print(f"Model not found: {model_path}")
                 return False

        labels = load_labels(label_path)
        interpreter = Interpreter(model_path=model_path)
        interpreter.allocate_tensors()
        input_details = interpreter.get_input_details()
        output_details = interpreter.get_output_details()
        current_model_name = model_name
        print(f"Model loaded: {model_name}")
        return True
    except Exception as e:
        print(f"Error loading model {model_name}: {e}")
        return False

def rgb888_to_rgb565(img):
    r = img[..., 0].astype(np.uint16)
    g = img[..., 1].astype(np.uint16)
    b = img[..., 2].astype(np.uint16)
    rgb565 = ((r & 0xF8) << 8) | ((g & 0xFC) << 3) | (b >> 3)
    high_byte = (rgb565 >> 8) & 0xFF
    low_byte = rgb565 & 0xFF
    out = np.stack((high_byte, low_byte), axis=-1).astype(np.uint8)
    return out

def process_image(image_path):
    global interpreter, input_details, output_details
    
    if interpreter is None:
        return None, []

    frame = cv2.imread(image_path)
    if frame is None:
        return None, []

    start_time = time.time()
    
    # Preprocess
    input_shape = input_details[0]['shape']
    height = input_shape[1]
    width = input_shape[2]
    channels = input_shape[3]
    dtype = input_details[0]['dtype']
    
    print(f"Processing Image: Target Size={width}x{height}, Channels={channels}, Dtype={dtype}")
    
    img = cv2.cvtColor(frame, cv2.COLOR_BGR2RGB)
    img = cv2.resize(img, (width, height))
    
    if channels == 3:
        print("Model expects 3 channels (RGB888). Using standard RGB image.")
        pass # Already RGB from cvtColor
    elif channels == 2:
        print("Model expects 2 channels. Converting to RGB565.")
        img = rgb888_to_rgb565(img)
    elif channels == 1:
        print("Model expects 1 channel. Converting to Grayscale.")
        img = cv2.cvtColor(img, cv2.COLOR_RGB2GRAY)
        img = np.expand_dims(img, axis=-1)
    
    img = np.expand_dims(img, axis=0)
    
    if dtype == np.uint8:
        img = img.astype(np.uint8)
    elif dtype == np.int8:
        scale, zero_point = input_details[0]['quantization']
        if scale > 0:
             img = (img.astype(np.float32) / scale + zero_point).astype(np.int8)
        else:
             img = (img.astype(np.int16) - 128).astype(np.int8)
    elif dtype == np.float32:
        img = (img.astype(np.float32) - 127.5) / 127.5
    
    print(f"Input Tensor Stats - Min: {img.min():.2f}, Max: {img.max():.2f}, Mean: {img.mean():.2f}")

    try:
        interpreter.set_tensor(input_details[0]['index'], img)
        interpreter.invoke()
    except Exception as e:
        print(f"Inference Error: {e}")
        return frame, []
    
    output_data = interpreter.get_tensor(output_details[0]['index'])
    
    output_scale, output_zero_point = output_details[0]['quantization']
    if output_scale > 0:
        output_data = (output_data.astype(np.float32) - output_zero_point) * output_scale
        
    results = np.squeeze(output_data)
    print(f"Raw Model Output (Dequantized): {results}")
    
    # --- Robust Prediction Logic ---
    
    def sigmoid(x):
        return 1 / (1 + np.exp(-x))
    
    def softmax(x):
        e_x = np.exp(x - np.max(x))
        return e_x / e_x.sum()

    prob_healthy = 0.0
    prob_unhealthy = 0.0

    if results.size == 1:
        # Binary Classification (Single Output)
        val = float(results)
        
        # Check if output is Logits (unbounded) or Probability (0-1)
        if val < 0.0 or val > 1.0:
            print("Output detected as Logits. Applying Sigmoid.")
            val = sigmoid(val)
            
        # Assumption: Output is Probability of Class 1 (Unhealthy)
        prob_unhealthy = val
        prob_healthy = 1.0 - val
        
    else:
        # Multi-class (Vector Output)
        # Check if we need Softmax
        if np.abs(np.sum(results) - 1.0) > 0.05:
             print("Output does not sum to 1. Applying Softmax.")
             probs = softmax(results)
        else:
             probs = results
        
        # Map probabilities to classes
        if len(probs) >= 2:
            prob_healthy = float(probs[0])
            prob_unhealthy = float(probs[1])
        else:
            prob_healthy = float(probs[0])
            prob_unhealthy = 0.0

    # Decision
    if prob_unhealthy > prob_healthy:
        class_id = 1
        confidence = prob_unhealthy
    else:
        class_id = 0
        confidence = prob_healthy
    
    top_label = labels.get(class_id, f"Class {class_id}")
    print(f"Probabilities -> Healthy: {prob_healthy:.4f}, Unhealthy: {prob_unhealthy:.4f}")
    print(f"Selected: {top_label} ({confidence:.2%})")
    
    end_time = time.time()
    inference_time = (end_time - start_time) * 1000 
    
    # Visualization
    panel_width = 350
    required_height = 300 
    final_height = max(frame.shape[0], required_height)
    
    panel = np.zeros((final_height, panel_width, 3), dtype=np.uint8)
    
    WHITE = (255, 255, 255)
    GRAY = (200, 200, 200)
    GREEN = (0, 255, 0)
    RED = (0, 0, 255)
    
    y = 40
    cv2.putText(panel, "Inference Results", (10, y), cv2.FONT_HERSHEY_SIMPLEX, 0.8, WHITE, 2)
    y += 40
    
    cv2.putText(panel, "Prediction:", (10, y), cv2.FONT_HERSHEY_SIMPLEX, 0.7, GRAY, 1)
    y += 30
    pred_color = GREEN if class_id == 0 else RED
    cv2.putText(panel, f"{top_label}", (20, y), cv2.FONT_HERSHEY_SIMPLEX, 1.0, pred_color, 2)
    y += 40
    
    cv2.putText(panel, "Confidence:", (10, y), cv2.FONT_HERSHEY_SIMPLEX, 0.7, GRAY, 1)
    y += 30
    cv2.putText(panel, f"{confidence:.2%}", (20, y), cv2.FONT_HERSHEY_SIMPLEX, 1.0, WHITE, 2)
    
    y += 20
    bar_width = int(confidence * (panel_width - 40))
    cv2.rectangle(panel, (20, y), (20 + bar_width, y + 15), pred_color, -1)
    cv2.rectangle(panel, (20, y), (panel_width - 20, y + 15), GRAY, 1)
    y += 40
    
    cv2.putText(panel, f"Time: {inference_time:.2f} ms", (10, y), cv2.FONT_HERSHEY_SIMPLEX, 0.6, GRAY, 1)
    y += 40
    
    cv2.putText(panel, "Raw Output:", (10, y), cv2.FONT_HERSHEY_SIMPLEX, 0.6, GRAY, 1)
    y += 25
    raw_str = str(results)
    if len(raw_str) > 30: raw_str = raw_str[:27] + "..."
    cv2.putText(panel, raw_str, (10, y), cv2.FONT_HERSHEY_SIMPLEX, 0.5, WHITE, 1)

    combined_width = frame.shape[1] + panel_width
    combined_image = np.zeros((final_height, combined_width, 3), dtype=np.uint8)
    
    y_offset = (final_height - frame.shape[0]) // 2
    combined_image[y_offset:y_offset+frame.shape[0], :frame.shape[1]] = frame
    combined_image[:, frame.shape[1]:] = panel
    
    return combined_image, [(class_id, confidence)]

@app.route('/', methods=['GET', 'POST'])
def index():
    global current_image_path, current_model_name
    
    image_data = None
    
    # Handle POST requests
    if request.method == 'POST':
        action = request.form.get('action')
        
        # 1. Upload Image
        if action == 'upload':
            if 'file' in request.files:
                file = request.files['file']
                if file.filename != '':
                    filename = secure_filename(file.filename)
                    filepath = os.path.join(app.config['UPLOAD_FOLDER'], filename)
                    file.save(filepath)
                    current_image_path = filepath
        
        # 2. Run Inference
        elif action == 'inference':
            model_name = request.form.get('model_name')
            if model_name:
                # Init model if needed
                if model_name != current_model_name:
                    init_model(model_name, DEFAULT_LABELS)
                
                # Run inference if image exists
                if current_image_path and os.path.exists(current_image_path):
                    processed_frame, _ = process_image(current_image_path)
                    if processed_frame is not None:
                        ret, buffer = cv2.imencode('.jpg', processed_frame)
                        image_data = base64.b64encode(buffer).decode('utf-8')

    # If no inference result yet, but image exists, show raw image
    if image_data is None and current_image_path and os.path.exists(current_image_path):
        img = cv2.imread(current_image_path)
        if img is not None:
            ret, buffer = cv2.imencode('.jpg', img)
            image_data = base64.b64encode(buffer).decode('utf-8')

    models = get_available_models()

    return render_template_string('''
        <html>
        <head>
            <title>Plant Disease Detection</title>
            <meta http-equiv="Cache-Control" content="no-cache, no-store, must-revalidate" />
            <meta http-equiv="Pragma" content="no-cache" />
            <meta http-equiv="Expires" content="0" />
            <style>
                body { font-family: 'Segoe UI', Tahoma, Geneva, Verdana, sans-serif; text-align: center; background-color: #1a1a1a; color: white; margin: 0; padding: 20px; }
                h1 { margin-bottom: 20px; }
                .container { display: flex; justify-content: center; align-items: center; flex-direction: column; }
                img { border: 2px solid #444; border-radius: 8px; box-shadow: 0 4px 8px rgba(0,0,0,0.5); max-width: 90%; height: auto; margin-bottom: 20px; }
                .control-panel { background: #333; padding: 20px; border-radius: 8px; margin-top: 20px; width: 80%; max-width: 600px; }
                select, input[type="file"] { margin-bottom: 10px; padding: 8px; border-radius: 4px; border: 1px solid #555; background: #222; color: white; width: 100%; }
                button { background-color: #007bff; color: white; border: none; padding: 10px 20px; border-radius: 4px; cursor: pointer; font-size: 16px; width: 100%; margin-top: 5px; }
                button:hover { background-color: #0056b3; }
                button.secondary { background-color: #6c757d; }
                button.secondary:hover { background-color: #5a6268; }
                label { display: block; text-align: left; margin-bottom: 5px; color: #ccc; }
                .step { border-bottom: 1px solid #444; padding-bottom: 15px; margin-bottom: 15px; }
                .step:last-child { border-bottom: none; }
            </style>
        </head>
        <body>
            <div class="container">
                <h1>UNO Q Edge AI - Plant Disease Detection</h1>
                
                {% if image_data %}
                    <img src="data:image/jpeg;base64,{{ image_data }}">
                {% else %}
                    <div style="height: 300px; width: 100%; display: flex; align-items: center; justify-content: center; border: 2px dashed #555; border-radius: 8px; color: #777; margin-bottom: 20px;">
                        No Image Loaded
                    </div>
                {% endif %}
                
                <div class="control-panel">
                    <div class="step">
                        <h3>Step 1: Load Image</h3>
                        <form method="post" enctype="multipart/form-data">
                            <input type="hidden" name="action" value="upload">
                            <input type="file" name="file" accept="image/*" required>
                            <button type="submit" class="secondary">Load Image</button>
                        </form>
                    </div>
                    
                    <div class="step">
                        <h3>Step 2: Run Inference</h3>
                        <form method="post">
                            <input type="hidden" name="action" value="inference">
                            <label for="model_name">Select Model:</label>
                            <select name="model_name" id="model_name">
                                {% for model in models %}
                                    <option value="{{ model }}" {% if model == current_model %}selected{% endif %}>{{ model }}</option>
                                {% endfor %}
                            </select>
                            <button type="submit">Run Inference</button>
                        </form>
                    </div>
                </div>
                
                <div class="status">Running on Flask</div>
            </div>
        </body>
        </html>
    ''', image_data=image_data, models=models, current_model=current_model_name)

@app.after_request
def add_header(response):
    """
    Add headers to both force latest IE rendering engine or Chrome Frame,
    and also to cache the rendered page for 10 minutes.
    """
    response.headers["Cache-Control"] = "no-cache, no-store, must-revalidate"
    response.headers["Pragma"] = "no-cache"
    response.headers["Expires"] = "0"
    return response

if __name__ == '__main__':
    parser = argparse.ArgumentParser(description='Plant Disease Detection with Flask')
    parser.add_argument('--model', type=str, default='mobilenetv2_model.tflite', help='Default model name')
    parser.add_argument('--labels', type=str, default=DEFAULT_LABELS, help='Path to labels file')
    args = parser.parse_args()
    
    # Run Flask app
    app.run(host='0.0.0.0', port=5000, debug=False)
