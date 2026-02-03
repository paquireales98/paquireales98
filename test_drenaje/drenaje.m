%% 1. Definición de Parámetros
tau = 1;           % constante de tiempo
Rmax = 40;         % Valor máximo de R
ADT = 30;          % Valor de ADT (Umbral de drenaje)
Zr = 0.5;          % Valor de Zr
r_const = 1;       % constante r (renombrada para evitar conflicto)

% Extendemos el rango de Rk hacia abajo para ver el comportamiento
% cuando NO debería haber drenaje (valores < ADT)
Rk = linspace(10, 50, 800); 

%% 2. Función Original (Físicamente válida solo si R > ADT)
% Nota: Esta ecuación genera valores negativos si R < ADT, lo cual
% es incorrecto para un modelo de drenaje en optimización.
deltaR_orig = tau * (Rmax - ADT) .* ...
    (exp(r_const.*(Rk - ADT)./(1000 * Zr)) - 1) ./ ...
    (exp(r_const.*(Rmax - ADT)./(1000 * Zr)) - 1);

%% 3. Función Propuesta: "Softplus Algebraico" (Continua y Positiva)
% Paso A: Calcular la pendiente efectiva de tu función original.
% Tomamos el punto máximo para ver la inclinación real.
val_en_Rmax = tau * (Rmax - ADT) * ...
    (exp(r_const*(Rmax - ADT)/(1000 * Zr)) - 1) / ...
    (exp(r_const*(Rmax - ADT)/(1000 * Zr)) - 1);
pendiente = val_en_Rmax / (Rmax - ADT);

% Paso B: Definir variable de desviación (x) y suavizado (epsilon)
x = Rk - ADT; 
epsilon = 0.5; % AJUSTE:
               % 0.1 = Curva muy cerrada (casi esquina)
               % 2.0 = Curva muy amplia y suave

% Paso C: Fórmula Algebraica Suave (Max approximation)
% Matemáticamente: (x + sqrt(x^2 + eps)) / 2  se aproxima a max(0, x)
deltaR_smooth = pendiente .* (x + sqrt(x.^2 + epsilon)) ./ 2;

%% 4. Gráficas
figure('Color', 'w', 'Position', [100, 100, 900, 500]);
hold on; grid on;

% Zona de "No Drenaje" (Visualización)
xpatch = [min(Rk) ADT ADT min(Rk)];
ypatch = [-10 -10 20 20];
patch(xpatch, ypatch, [0.9 0.9 0.9], 'FaceAlpha', 0.3, 'EdgeColor', 'none', 'DisplayName', 'Zona R < ADT');

% Graficar Original
plot(Rk, deltaR_orig, 'b--', 'LineWidth', 1.5, 'DisplayName', 'Original (Negativa si R<ADT)');

% Graficar Propuesta
plot(Rk, deltaR_smooth, 'r-', 'LineWidth', 2.5, 'DisplayName', 'Propuesta (Softplus)');

% Decoración
xline(ADT, 'k:', 'Label', 'ADT (Capacidad de Campo)', 'LabelVerticalAlignment', 'top');
yline(0, 'k-', 'HandleVisibility', 'off'); % Eje 0
xlabel('Contenido de agua R(k)');
ylabel('Drenaje \Delta R');
title('Comparación: Función de Drenaje para MPC');
legend('Location', 'southeast'); % Muevo la leyenda para dejar espacio a las ecuaciones
ylim([-5 15]); % Zoom en la zona de interés
xlim([20 45]);

% --- SECCIÓN AÑADIDA: Visualización de Ecuaciones (LaTeX) ---

% Ecuación Propuesta (En Rojo)
text(21, 13, '\textbf{Propuesta (Softplus):}', 'Interpreter', 'latex', 'Color', 'r', 'FontSize', 12);
text(21, 11, '$\Delta R \approx m \cdot \frac{x + \sqrt{x^2 + \epsilon}}{2}$', ...
    'Interpreter', 'latex', 'Color', 'r', 'FontSize', 14);
text(21, 9, ['donde $x = R - ADT$ y $m \approx ' num2str(pendiente, '%.2f') '$'], ...
    'Interpreter', 'latex', 'Color', 'k', 'FontSize', 10);

% Ecuación Original (En Azul) - Simplificada para visualización
text(21, 6, '\textbf{Original:}', 'Interpreter', 'latex', 'Color', 'b', 'FontSize', 12);
text(21, 4, '$\Delta R = \tau(R_{max}-ADT) \frac{e^{\dots} - 1}{e^{\dots} - 1}$', ...
    'Interpreter', 'latex', 'Color', 'b', 'FontSize', 12);