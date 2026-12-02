import os
import sys
import time
import numpy as np
import tensorflow as tf
from PIL import Image, ImageTk
import tkinter as tk
from tkinter import filedialog, ttk, messagebox

# Constants
MODELS_DIR = os.path.join(os.path.dirname(os.path.dirname(os.path.abspath(__file__))), "models")
CLASSES = ["Healthy", "Unhealthy"]

class TFLiteApp:
    def __init__(self, root):
        self.root = root
        self.root.title("Cotton Plant Disease Detection (TFLite)")
        self.root.geometry("800x600")
        
        self.interpreter = None
        self.input_details = None
        self.output_details = None
        self.current_image = None
        
        self.create_widgets()
        self.load_model_list()

    def create_widgets(self):
        # Top Frame: Configuration
        config_frame = tk.LabelFrame(self.root, text="Configuration", padx=10, pady=10)
        config_frame.pack(fill="x", padx=10, pady=5)
        
        tk.Label(config_frame, text="Select Model:").pack(side="left")
        
        self.model_combo = ttk.Combobox(config_frame, state="readonly", width=50)
        self.model_combo.pack(side="left", padx=10)
        self.model_combo.bind("<<ComboboxSelected>>", self.load_selected_model)
        
        self.model_info_label = tk.Label(config_frame, text="No model loaded", fg="gray")
        self.model_info_label.pack(side="left", padx=10)

        # Middle Frame: Image & Results
        content_frame = tk.Frame(self.root)
        content_frame.pack(fill="both", expand=True, padx=10, pady=5)
        
        # Left: Image Display
        self.image_frame = tk.LabelFrame(content_frame, text="Input Image", width=400)
        self.image_frame.pack(side="left", fill="both", expand=True, padx=5)
        
        self.image_label = tk.Label(self.image_frame, text="No image selected")
        self.image_label.pack(expand=True)
        
        btn_frame = tk.Frame(self.image_frame)
        btn_frame.pack(fill="x", pady=5)
        tk.Button(btn_frame, text="Load Image", command=self.load_image).pack(side="left", padx=5)
        tk.Button(btn_frame, text="Run Inference", command=self.run_inference, bg="#dddddd").pack(side="right", padx=5)

        # Right: Results
        self.result_frame = tk.LabelFrame(content_frame, text="Inference Results", width=300)
        self.result_frame.pack(side="right", fill="both", expand=True, padx=5)
        
        self.result_text = tk.Text(self.result_frame, height=15, width=40, state="disabled")
        self.result_text.pack(padx=5, pady=5, fill="both", expand=True)
        
        # Progress Bar for confidence
        self.progress_var = tk.DoubleVar()
        self.progress_bar = ttk.Progressbar(self.result_frame, variable=self.progress_var, maximum=100)
        self.progress_bar.pack(fill="x", padx=5, pady=10)
        self.confidence_label = tk.Label(self.result_frame, text="Confidence: 0%")
        self.confidence_label.pack()

    def load_model_list(self):
        if not os.path.exists(MODELS_DIR):
            messagebox.showerror("Error", f"Models directory not found: {MODELS_DIR}")
            return

        model_files = [f for f in os.listdir(MODELS_DIR) if f.endswith('.tflite')]
        if not model_files:
            messagebox.showwarning("Warning", "No .tflite models found in saved_models directory.")
            return
            
        self.model_combo['values'] = model_files
        if model_files:
            self.model_combo.current(0)
            self.load_selected_model(None)

    def load_selected_model(self, event):
        model_name = self.model_combo.get()
        model_path = os.path.join(MODELS_DIR, model_name)
        
        try:
            self.interpreter = tf.lite.Interpreter(model_path=model_path)
            self.interpreter.allocate_tensors()
            
            self.input_details = self.interpreter.get_input_details()
            self.output_details = self.interpreter.get_output_details()
            
            input_shape = self.input_details[0]['shape']
            input_type = self.input_details[0]['dtype']
            
            info_text = f"Input: {input_shape} ({np.dtype(input_type).name})"
            self.model_info_label.config(text=info_text, fg="green")
            
        except Exception as e:
            self.model_info_label.config(text="Error loading model", fg="red")
            messagebox.showerror("Error", f"Failed to load model: {e}")

    def load_image(self):
        file_path = filedialog.askopenfilename(filetypes=[("Images", "*.jpg *.jpeg *.png *.bmp")])
        if file_path:
            try:
                self.current_image = Image.open(file_path).convert('RGB')
                
                # Resize for display (keep aspect ratio)
                display_img = self.current_image.copy()
                display_img.thumbnail((380, 380))
                self.tk_image = ImageTk.PhotoImage(display_img)
                
                self.image_label.config(image=self.tk_image, text="")
                self.result_text.config(state="normal")
                self.result_text.delete(1.0, tk.END)
                self.result_text.config(state="disabled")
                self.progress_var.set(0)
                self.confidence_label.config(text="Confidence: 0%")
                
            except Exception as e:
                messagebox.showerror("Error", f"Failed to load image: {e}")

    def run_inference(self):
        if self.interpreter is None:
            messagebox.showwarning("Warning", "Please select a model first.")
            return
        if self.current_image is None:
            messagebox.showwarning("Warning", "Please load an image first.")
            return

        try:
            # Preprocess
            input_shape = self.input_details[0]['shape']
            target_h, target_w = input_shape[1], input_shape[2]
            
            img = self.current_image.resize((target_w, target_h))
            img_array = np.array(img)
            
            # Handle batch dimension
            if len(img_array.shape) == 3:
                img_array = np.expand_dims(img_array, axis=0)
            
            # Handle channels
            expected_channels = input_shape[-1]
            if expected_channels == 1:
                img_array = np.mean(img_array, axis=-1, keepdims=True)
            
            # Quantization / Type conversion
            input_type = self.input_details[0]['dtype']
            if input_type == np.float32:
                img_array = (img_array.astype(np.float32) / 255.0)
            elif input_type == np.int8:
                scale, zero_point = self.input_details[0]['quantization']
                if scale > 0:
                     img_array = (img_array / scale + zero_point).astype(np.int8)
                else:
                     img_array = (img_array.astype(np.int8) - 128)
            elif input_type == np.uint8:
                img_array = img_array.astype(np.uint8)

            # Set tensor
            self.interpreter.set_tensor(self.input_details[0]['index'], img_array)

            # Invoke
            start_time = time.time()
            self.interpreter.invoke()
            end_time = time.time()
            
            # Get output
            output_data = self.interpreter.get_tensor(self.output_details[0]['index'])
            
            # Dequantize
            output_scale, output_zero_point = self.output_details[0]['quantization']
            if output_scale > 0:
                output_data = (output_data.astype(np.float32) - output_zero_point) * output_scale
            
            # Process Result
            prediction = output_data[0]
            if prediction.size == 1:
                score = float(prediction)
                class_id = 1 if score > 0.5 else 0
                confidence = score if class_id == 1 else 1 - score
            else:
                class_id = np.argmax(prediction)
                confidence = float(prediction[class_id])
            
            label = CLASSES[class_id]
            inference_time_ms = (end_time - start_time) * 1000
            
            # Update UI
            result_str = f"Prediction: {label}\n"
            result_str += f"Confidence: {confidence:.2%}\n"
            result_str += f"Time: {inference_time_ms:.2f} ms\n\n"
            result_str += f"Raw Output: {prediction}"
            
            self.result_text.config(state="normal")
            self.result_text.delete(1.0, tk.END)
            self.result_text.insert(tk.END, result_str)
            self.result_text.config(state="disabled")
            
            self.progress_var.set(confidence * 100)
            self.confidence_label.config(text=f"Confidence: {confidence:.2%}")
            
        except Exception as e:
            messagebox.showerror("Error", f"Inference failed: {e}")

if __name__ == "__main__":
    root = tk.Tk()
    app = TFLiteApp(root)
    root.mainloop()
