// Look: the colours, the letters and the shapes of everything Claudi draws.
using System;
using System.IO;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Markup;
using System.Windows.Media;

namespace Claudi;

public static class Look {
  static SolidColorBrush B(byte a, byte r, byte g, byte b) { var x = new SolidColorBrush(Color.FromArgb(a, r, g, b)); x.Freeze(); return x; }
  public static readonly Brush Ink = B(255, 251, 243, 238), Dim = B(255, 206, 186, 177), Night = B(244, 24, 17, 19), Floor = B(255, 24, 17, 19), Line = B(34, 255, 255, 255), Weak = B(30, 255, 255, 255), Edge = B(70, 255, 255, 255), Coral = B(255, 255, 140, 97), Dark = B(255, 41, 13, 8);
  static FontFamily? font;
  /// <summary>IBM Plex Sans Hebrew, from inside the program.</summary>
  public static FontFamily Font(string folder) {
    if (font != null) return font; var dir = Path.Combine(folder, "fonts");
    try {
      Directory.CreateDirectory(dir); foreach (var n in new[] { "plex_regular.ttf", "plex_semibold.ttf" }) { using var s = typeof(Look).Assembly.GetManifestResourceStream(n)!; var to = Path.Combine(dir, n); if (File.Exists(to) && new FileInfo(to).Length == s.Length) continue; using var f = File.Create(to); s.CopyTo(f); }
      return font = new(new Uri(dir + Path.DirectorySeparatorChar), "./#IBM Plex Sans Hebrew, Segoe UI");
    } catch (Exception e) when (e is IOException or UnauthorizedAccessException) { Log.Write("fonts: " + e.GetType().Name); return font = new("Segoe UI"); }
  }
  const string Xaml = """
    <ResourceDictionary xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation" xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml">
      <Style TargetType="Button">
        <Setter Property="Foreground" Value="#FBF3EE"/><Setter Property="Background" Value="#1EFFFFFF"/><Setter Property="FontSize" Value="14.5"/><Setter Property="FontWeight" Value="SemiBold"/><Setter Property="MinHeight" Value="44"/><Setter Property="MinWidth" Value="44"/><Setter Property="Padding" Value="16,0"/><Setter Property="Cursor" Value="Hand"/><Setter Property="FocusVisualStyle" Value="{x:Null}"/>
        <Setter Property="Template"><Setter.Value><ControlTemplate TargetType="Button">
          <Border x:Name="b" Background="{TemplateBinding Background}" CornerRadius="12" BorderThickness="2" BorderBrush="Transparent" Padding="{TemplateBinding Padding}"><ContentPresenter HorizontalAlignment="Center" VerticalAlignment="Center"/></Border>
          <ControlTemplate.Triggers>
            <Trigger Property="IsMouseOver" Value="True"><Setter TargetName="b" Property="Opacity" Value="0.86"/></Trigger>
            <Trigger Property="IsPressed" Value="True"><Setter TargetName="b" Property="Opacity" Value="0.7"/></Trigger>
            <Trigger Property="IsKeyboardFocused" Value="True"><Setter TargetName="b" Property="BorderBrush" Value="#FBF3EE"/></Trigger>
            <Trigger Property="IsEnabled" Value="False"><Setter TargetName="b" Property="Opacity" Value="0.45"/></Trigger>
          </ControlTemplate.Triggers>
        </ControlTemplate></Setter.Value></Setter>
      </Style>
      <Style TargetType="RadioButton">
        <Setter Property="Foreground" Value="#FBF3EE"/><Setter Property="Cursor" Value="Hand"/><Setter Property="FocusVisualStyle" Value="{x:Null}"/><Setter Property="MinHeight" Value="44"/>
        <Setter Property="Template"><Setter.Value><ControlTemplate TargetType="RadioButton">
          <Border x:Name="b" Background="Transparent" CornerRadius="12" BorderThickness="2" BorderBrush="Transparent" Padding="8,7"><DockPanel>
            <Grid Width="22" Height="22" VerticalAlignment="Top" Margin="0,1,12,0"><Ellipse x:Name="r" Stroke="#CEBAB1" StrokeThickness="2"/><Ellipse x:Name="d" Width="12" Height="12" Fill="#FF8C61" Visibility="Collapsed"/></Grid>
            <ContentPresenter VerticalAlignment="Center"/></DockPanel></Border>
          <ControlTemplate.Triggers>
            <Trigger Property="IsMouseOver" Value="True"><Setter TargetName="b" Property="Background" Value="#12FFFFFF"/></Trigger>
            <Trigger Property="IsChecked" Value="True"><Setter TargetName="d" Property="Visibility" Value="Visible"/><Setter TargetName="r" Property="Stroke" Value="#FF8C61"/></Trigger>
            <Trigger Property="IsKeyboardFocused" Value="True"><Setter TargetName="b" Property="BorderBrush" Value="#FBF3EE"/></Trigger>
          </ControlTemplate.Triggers>
        </ControlTemplate></Setter.Value></Setter>
      </Style>
      <Style TargetType="CheckBox">
        <Setter Property="Foreground" Value="#FBF3EE"/><Setter Property="Cursor" Value="Hand"/><Setter Property="FocusVisualStyle" Value="{x:Null}"/><Setter Property="MinHeight" Value="44"/>
        <Setter Property="Template"><Setter.Value><ControlTemplate TargetType="CheckBox">
          <Border x:Name="b" Background="Transparent" CornerRadius="12" BorderThickness="2" BorderBrush="Transparent" Padding="8,7"><DockPanel>
            <Border x:Name="t" DockPanel.Dock="Right" Width="46" Height="26" CornerRadius="13" Background="#24FFFFFF" BorderBrush="#CEBAB1" BorderThickness="2" VerticalAlignment="Center" Margin="12,0,0,0"><Ellipse x:Name="k" Width="16" Height="16" Fill="#CEBAB1" HorizontalAlignment="Left" Margin="3,0"/></Border>
            <ContentPresenter VerticalAlignment="Center"/></DockPanel></Border>
          <ControlTemplate.Triggers>
            <Trigger Property="IsMouseOver" Value="True"><Setter TargetName="b" Property="Background" Value="#12FFFFFF"/></Trigger>
            <Trigger Property="IsChecked" Value="True"><Setter TargetName="t" Property="Background" Value="#FF8C61"/><Setter TargetName="t" Property="BorderBrush" Value="#FF8C61"/><Setter TargetName="k" Property="Fill" Value="#290D08"/><Setter TargetName="k" Property="HorizontalAlignment" Value="Right"/></Trigger>
            <Trigger Property="IsKeyboardFocused" Value="True"><Setter TargetName="b" Property="BorderBrush" Value="#FBF3EE"/></Trigger>
          </ControlTemplate.Triggers>
        </ControlTemplate></Setter.Value></Setter>
      </Style>
      <Style TargetType="TextBox">
        <Setter Property="Foreground" Value="#FBF3EE"/><Setter Property="Background" Value="Transparent"/><Setter Property="CaretBrush" Value="#FF8C61"/><Setter Property="SelectionBrush" Value="#FF8C61"/><Setter Property="BorderThickness" Value="0"/><Setter Property="TextWrapping" Value="Wrap"/><Setter Property="FocusVisualStyle" Value="{x:Null}"/>
        <Setter Property="Template"><Setter.Value><ControlTemplate TargetType="TextBox"><ScrollViewer x:Name="PART_ContentHost" Background="{TemplateBinding Background}" Padding="{TemplateBinding Padding}"/></ControlTemplate></Setter.Value></Setter>
      </Style>
      <Style TargetType="PasswordBox">
        <Setter Property="Foreground" Value="#FBF3EE"/><Setter Property="Background" Value="#24FFFFFF"/><Setter Property="CaretBrush" Value="#FF8C61"/><Setter Property="SelectionBrush" Value="#FF8C61"/><Setter Property="FocusVisualStyle" Value="{x:Null}"/>
        <Setter Property="Template"><Setter.Value><ControlTemplate TargetType="PasswordBox"><Border x:Name="b" CornerRadius="12" BorderThickness="1.5" BorderBrush="#998B85" Background="{TemplateBinding Background}"><ScrollViewer x:Name="PART_ContentHost" Padding="{TemplateBinding Padding}" VerticalAlignment="Center"/></Border>
          <ControlTemplate.Triggers><Trigger Property="IsKeyboardFocused" Value="True"><Setter TargetName="b" Property="BorderBrush" Value="#FF8C61"/></Trigger></ControlTemplate.Triggers></ControlTemplate></Setter.Value></Setter>
      </Style>
      <Style x:Key="Field" TargetType="TextBox">
        <Setter Property="Foreground" Value="#FBF3EE"/><Setter Property="Background" Value="#24FFFFFF"/><Setter Property="CaretBrush" Value="#FF8C61"/><Setter Property="SelectionBrush" Value="#FF8C61"/><Setter Property="FocusVisualStyle" Value="{x:Null}"/><Setter Property="TextWrapping" Value="Wrap"/>
        <Setter Property="Template"><Setter.Value><ControlTemplate TargetType="TextBox"><Border x:Name="b" CornerRadius="12" BorderThickness="1.5" BorderBrush="#998B85" Background="{TemplateBinding Background}"><ScrollViewer x:Name="PART_ContentHost" Padding="{TemplateBinding Padding}" VerticalAlignment="Center"/></Border>
          <ControlTemplate.Triggers><Trigger Property="IsKeyboardFocused" Value="True"><Setter TargetName="b" Property="BorderBrush" Value="#FF8C61"/></Trigger></ControlTemplate.Triggers></ControlTemplate></Setter.Value></Setter>
      </Style>
      <Style TargetType="ScrollBar">
        <Setter Property="Width" Value="8"/><Setter Property="MinWidth" Value="8"/>
        <Setter Property="Template"><Setter.Value><ControlTemplate TargetType="ScrollBar">
          <Track x:Name="PART_Track" IsDirectionReversed="True"><Track.Thumb><Thumb><Thumb.Template><ControlTemplate TargetType="Thumb"><Border CornerRadius="3" Margin="1" Background="#55FFFFFF"/></ControlTemplate></Thumb.Template></Thumb></Track.Thumb></Track>
        </ControlTemplate></Setter.Value></Setter>
        <Style.Triggers><Trigger Property="Orientation" Value="Horizontal"><Setter Property="Height" Value="0"/><Setter Property="MinHeight" Value="0"/><Setter Property="Width" Value="Auto"/></Trigger></Style.Triggers>
      </Style>
    </ResourceDictionary>
    """;
  public static ResourceDictionary Styles() => (ResourceDictionary)XamlReader.Parse(Xaml);
  public static Button Button(string text, bool strong, Action go) { var b = new Button { Content = text }; if (strong) { b.Background = Coral; b.Foreground = Dark; } b.Click += (_, _) => go(); return b; }
}
