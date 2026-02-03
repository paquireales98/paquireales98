clear all
clc
close all
% --- Parámetros de la función ---
ADT = 30;      % Ejemplo: posición x conocida
y0 = 0.1;      % Ejemplo: valor y conocido
DPmax = 10;
%a = 0.5;    % Ejemplo: parámetro de la exponencial
Rmax = ADT+10;
f = @(a) (DPmax/(exp(a*Rmax)))*(exp(a*ADT)) - y0;
a = fsolve(f, 0.5);
%a = DPmax/(exp(b*ADT)-1);
% --- Rango de x a graficar ---
x = linspace(0, ADT+10, 100);

% --- Función a graficar ---
y = DPmax * (exp(a * x)) / (exp(a * (Rmax)));

% --- Graficar ---
figure
plot(x, y, 'LineWidth', 2)
hold on
plot(ADT, y0, 'ro', 'MarkerFaceColor','r')     % Marca el punto (ADT, y0)
plot(0, 0, 'ko', 'MarkerFaceColor','k')       % Marca el punto (0, 0)
grid on
xlabel('x')
ylabel('y')
title('Función: y = y_0 * (exp(a x)) / (exp(a x_0))')
legend('y(x)', '(x_0, y_0)', '(0,0)')